'use strict';

const http = require('node:http');
const {handleBudget} = require('./policy.cjs');

function configuration(env) {
  const config = {
    project: 'toco-aaae8', number: env.TOCO_PROJECT_NUMBER, account: env.TOCO_BILLING_ACCOUNT,
    budget: env.TOCO_BUDGET_ID, subscription: env.TOCO_BUDGET_SUBSCRIPTION,
    bucket: env.TOCO_CONTROL_BUCKET, mode: env.TOCO_CONTROL_MODE ?? 'observe',
  };
  const project = env.TOCO_CONTROL_PROJECT;
  if (!env.K_SERVICE || !/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(project ?? '') || project === config.project ||
      !/^\d{6,20}$/.test(config.number ?? '') || !/^[A-Z0-9]{6}(-[A-Z0-9]{6}){2}$/.test(config.account ?? '') ||
      !/^[a-z0-9-]{28,64}$/i.test(config.budget ?? '') || !/^[a-z0-9][a-z0-9._-]{2,62}$/.test(config.bucket ?? '') ||
      !config.subscription?.startsWith(`projects/${project}/subscriptions/`) ||
      !/^projects\/[^/]+\/subscriptions\/[A-Za-z][A-Za-z0-9._~-]{2,200}$/.test(config.subscription) ||
      !['observe', 'armed'].includes(config.mode)) throw new Error('Invalid independent control configuration');
  return {...config, controlProject: project};
}

function cloud(config) {
  let identity;
  async function token() {
    if (identity?.expires > Date.now()) return identity.value;
    const response = await fetch('http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token', {
      headers: {'Metadata-Flavor': 'Google'}, redirect: 'error', signal: AbortSignal.timeout(5000),
    });
    if (!response.ok) throw new Error('Service identity unavailable');
    const result = await response.json();
    identity = {value: result.access_token, expires: Date.now() + (result.expires_in - 60) * 1000};
    return identity.value;
  }

  async function api(url, options = {}, absent = false) {
    const response = await fetch(url, {...options, redirect: 'error', signal: AbortSignal.timeout(8000), headers: {
      Authorization: `Bearer ${await token()}`, 'Content-Type': 'application/json', ...options.headers,
    }});
    if (absent && response.status === 404) return null;
    if (!response.ok) throw new Error(`Google API status ${response.status}`);
    return response.json();
  }

  const billing = `https://cloudbilling.googleapis.com/v1/projects/${config.project}/billingInfo`;
  const bucket = encodeURIComponent(config.bucket);
  return {
    getProject: () => api(`https://cloudresourcemanager.googleapis.com/v3/projects/${config.project}`),
    getBudget: () => api(`https://billingbudgets.googleapis.com/v1/billingAccounts/${config.account}/budgets/${config.budget}`),
    getBilling: () => api(billing),
    unlink: () => api(billing, {method: 'PUT', body: JSON.stringify({billingAccountName: ''})}),
    async readState(key) {
      const url = `https://storage.googleapis.com/storage/v1/b/${bucket}/o/${encodeURIComponent(key)}`;
      const meta = await api(url, {}, true);
      if (!meta) return null;
      const value = await api(`${url}?alt=media&generation=${encodeURIComponent(meta.generation)}`);
      return {value, generation: meta.generation};
    },
    async writeState(key, value, generation) {
      const query = new URLSearchParams({uploadType: 'media', name: key, ifGenerationMatch: generation});
      const result = await api(`https://storage.googleapis.com/upload/storage/v1/b/${bucket}/o?${query}`,
        {method: 'POST', body: JSON.stringify(value)});
      return result.generation;
    },
  };
}

async function start() {
  const config = configuration(process.env);
  const metadata = await fetch('http://metadata.google.internal/computeMetadata/v1/project/project-id', {
    headers: {'Metadata-Flavor': 'Google'}, redirect: 'error', signal: AbortSignal.timeout(5000),
  });
  if (!metadata.ok || (await metadata.text()).trim() !== config.controlProject) throw new Error('Unexpected control project');
  const services = cloud(config);
  http.createServer(async (request, response) => {
    if (request.method !== 'POST' || request.url !== '/budget') return response.writeHead(404).end();
    let body = '';
    try {
      for await (const chunk of request) {
        body += chunk;
        if (body.length > 32_000) return response.writeHead(413).end();
      }
      let notice;
      try { notice = JSON.parse(body); } catch { return response.writeHead(204).end(); }
      const result = await handleBudget(notice, config, services);
      if (result === 'scope-mismatch') {
        console.error('Toco billing control: budget scope mismatch');
        return response.writeHead(503).end();
      }
      console.log(`Toco billing control: ${result}`);
      return response.writeHead(204).end();
    } catch {
      console.error('Toco billing control: verification or unlink failed');
      return response.writeHead(503).end();
    }
  }).listen(Number(process.env.PORT ?? 8080), '0.0.0.0');
}

if (require.main === module) start().catch(() => {
  console.error('Toco billing control: invalid runtime or independent project');
  process.exitCode = 1;
});

module.exports = {configuration};
