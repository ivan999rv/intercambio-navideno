'use strict';

const http = require('node:http');
const {OAuth2Client} = require('google-auth-library');
const {handleBudget, parseInstant, targetProjectId} = require('./policy.cjs');

const pushAudience = 'https://toco-billing-control.invalid/pubsub';

function configuration(env) {
  const config = {
    project: targetProjectId, number: env.TOCO_PROJECT_NUMBER, account: env.TOCO_BILLING_ACCOUNT,
    budget: env.TOCO_BUDGET_ID, subscription: env.TOCO_BUDGET_SUBSCRIPTION,
    bucket: env.TOCO_CONTROL_BUCKET, mode: env.TOCO_CONTROL_MODE ?? 'observe', scopeEtag: env.TOCO_SCOPE_ETAG,
    armedAfter: parseInstant(env.TOCO_ARMED_AFTER),
  };
  const project = env.TOCO_CONTROL_PROJECT;
  if (!env.K_SERVICE || !/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(project ?? '') || project === config.project ||
      !/^\d{6,20}$/.test(config.number ?? '') || !/^[A-Z0-9]{6}(-[A-Z0-9]{6}){2}$/.test(config.account ?? '') ||
      !/^[a-z0-9-]{28,64}$/i.test(config.budget ?? '') || !/^[a-z0-9][a-z0-9._-]{2,62}$/.test(config.bucket ?? '') ||
      !config.subscription?.startsWith(`projects/${project}/subscriptions/`) ||
      !/^projects\/[^/]+\/subscriptions\/[A-Za-z][A-Za-z0-9._~-]{2,200}$/.test(config.subscription) ||
      !['observe', 'armed'].includes(config.mode)) throw new Error('Invalid independent control configuration');
  if (config.mode === 'armed' && (!/^\S{1,256}$/.test(config.scopeEtag ?? '') || !Number.isFinite(config.armedAfter))) {
    throw new Error('Arm requires approved budget version and activation time');
  }
  return {...config, controlProject: project, runtimeEmail: `toco-billing-runtime@${project}.iam.gserviceaccount.com`,
    pushEmail: `toco-billing-push@${project}.iam.gserviceaccount.com`};
}

function verifyPush(config, verifier = new OAuth2Client()) {
  return async function (authorization) {
    if (typeof authorization !== 'string' || authorization.length > 8000) return false;
    const token = /^Bearer ([\w-]+\.[\w-]+\.[\w-]+)$/i.exec(authorization)?.[1];
    if (!token) return false;
    try {
      const ticket = await verifier.verifyIdToken({idToken: token, audience: pushAudience});
      const claims = ticket.getPayload();
      return claims?.email === config.pushEmail && claims.email_verified === true;
    } catch {
      return false;
    }
  };
}

function cloud(config, fetcher = fetch) {
  let identity;
  async function token() {
    if (identity?.expires > Date.now()) return identity.value;
    const response = await fetcher('http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token', {
      headers: {'Metadata-Flavor': 'Google'}, redirect: 'error', signal: AbortSignal.timeout(5000),
    });
    if (!response.ok) throw new Error('Service identity unavailable');
    const result = await response.json();
    identity = {value: result.access_token, expires: Date.now() + (result.expires_in - 60) * 1000};
    return identity.value;
  }

  async function api(url, options = {}, absent = false) {
    const response = await fetcher(url, {...options, redirect: 'error', signal: AbortSignal.timeout(8000), headers: {
      Authorization: `Bearer ${await token()}`, 'Content-Type': 'application/json', ...options.headers,
    }});
    if (absent && response.status === 404) return null;
    if (!response.ok) throw new Error(`Google API status ${response.status}`);
    return response.json();
  }

  const billing = `https://cloudbilling.googleapis.com/v1/projects/${targetProjectId}/billingInfo`;
  const bucket = encodeURIComponent(config.bucket);
  return {
    getProject: () => api(`https://cloudresourcemanager.googleapis.com/v3/projects/${config.number}`),
    getBudget: () => api(`https://billingbudgets.googleapis.com/v1/billingAccounts/${config.account}/budgets/${config.budget}`),
    getBilling: () => api(billing),
    unlink: () => {
      if (config.mode !== 'armed') throw new Error('Billing writes are disabled in simulation');
      return api(billing, {method: 'PUT', body: JSON.stringify({billingAccountName: ''})});
    },
    async readState(key) {
      const url = `https://storage.googleapis.com/storage/v1/b/${bucket}/o/${encodeURIComponent(key)}`;
      const meta = await api(url, {}, true);
      if (!meta) return null;
      if (!/^\d+$/.test(meta.generation ?? '')) throw new Error('State generation unavailable');
      const value = await api(`${url}?alt=media&generation=${encodeURIComponent(meta.generation)}`);
      return {value, generation: meta.generation};
    },
    async writeState(key, value, generation) {
      const query = new URLSearchParams({uploadType: 'media', name: key, ifGenerationMatch: generation});
      const result = await api(`https://storage.googleapis.com/upload/storage/v1/b/${bucket}/o?${query}`,
        {method: 'POST', body: JSON.stringify(value)});
      if (!/^\d+$/.test(result.generation ?? '')) throw new Error('State generation unavailable');
      return result.generation;
    },
  };
}

function budgetReceiver(authorize, processNotice, log = console) {
  return async (request, response) => {
    if (request.method !== 'POST' || request.url !== '/budget') return response.writeHead(404).end();
    if (!await authorize(request.headers.authorization)) return response.writeHead(401).end();
    const chunks = [];
    let length = 0;
    try {
      for await (const chunk of request.iterator({destroyOnReturn: false})) {
        length += chunk.length;
        if (length > 32_000) {
          request.resume();
          return response.writeHead(204).end();
        }
        chunks.push(chunk);
      }
      let notice;
      try { notice = JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(Buffer.concat(chunks))); }
      catch { return response.writeHead(204).end(); }
      const result = await processNotice(notice);
      if (result === 'scope-mismatch') {
        log.error('Toco billing control: budget scope mismatch');
        return response.writeHead(204).end();
      }
      if (result !== 'ignored' && result !== 'below-threshold') log.log(`Toco billing control: ${result}`);
      return response.writeHead(204).end();
    } catch {
      log.error('Toco billing control: verification or unlink failed');
      return response.writeHead(503).end();
    }
  };
}

async function start() {
  const config = configuration(process.env);
  const metadata = async path => {
    const response = await fetch(`http://metadata.google.internal/computeMetadata/v1/${path}`, {
      headers: {'Metadata-Flavor': 'Google'}, redirect: 'error', signal: AbortSignal.timeout(5000),
    });
    if (!response.ok) throw new Error('Control metadata unavailable');
    return (await response.text()).trim();
  };
  const [project, identity] = await Promise.all([metadata('project/project-id'),
    metadata('instance/service-accounts/default/email')]);
  if (project !== config.controlProject || identity !== config.runtimeEmail) throw new Error('Unexpected control identity');
  const services = cloud(config);
  const receiver = budgetReceiver(verifyPush(config), notice => handleBudget(notice, config, services));
  http.createServer(receiver).listen(Number(process.env.PORT ?? 8080), '0.0.0.0');
}

if (require.main === module) start().catch(() => {
  console.error('Toco billing control: invalid runtime or independent project');
  process.exitCode = 1;
});

module.exports = {configuration, verifyPush, budgetReceiver, cloud};
