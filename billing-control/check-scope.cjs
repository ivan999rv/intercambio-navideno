'use strict';

const {readFileSync} = require('node:fs');
const {correctBudget, sourceTopic, targetProjectId} = require('./policy.cjs');

function verifyScope(project, billing, budget, account, budgetId) {
  const number = String(project?.projectNumber ?? '');
  if (!/^\d{6,20}$/.test(number) || project.projectId !== targetProjectId ||
      billing?.projectId !== targetProjectId || billing.billingEnabled !== true ||
      billing.billingAccountName !== `billingAccounts/${account}` ||
      !correctBudget(budget, {account, budget: budgetId, number, mode: 'observe'})) {
    throw new Error('El proyecto, su vínculo o el alcance del presupuesto no coinciden con Tocó. Mantén la simulación.');
  }
  return {project: targetProjectId, projectNumber: number, topic: sourceTopic, scopeEtag: budget.etag,
    creditTypesTreatment: budget.budgetFilter.creditTypesTreatment ?? 'INCLUDE_ALL_CREDITS',
    creditTypes: budget.budgetFilter.creditTypes ?? []};
}

if (require.main === module) {
  try {
    const [projectFile, billingFile, budgetFile, account, budgetId] = process.argv.slice(2);
    if (process.argv.length !== 7 || !/^[A-Z0-9]{6}(-[A-Z0-9]{6}){2}$/.test(account ?? '') ||
        !/^[a-z0-9-]{28,64}$/i.test(budgetId ?? '')) throw new Error('Proporciona los tres JSON, cuenta e ID del presupuesto.');
    const read = path => JSON.parse(readFileSync(path, 'utf8').replace(/^\uFEFF/, ''));
    const result = verifyScope(read(projectFile), read(billingFile), read(budgetFile), account, budgetId);
    console.log(JSON.stringify(result, null, 2));
  } catch (error) {
    console.error(error instanceof SyntaxError ? 'No se pudo leer el JSON de verificación.' : error.message);
    process.exitCode = 1;
  }
}

module.exports = {verifyScope};
