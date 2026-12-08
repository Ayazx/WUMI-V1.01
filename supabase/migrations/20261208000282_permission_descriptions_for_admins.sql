-- The staff page shows these descriptions to clinic admins when they grant or remove access.
-- Replace an internal build note and two empty descriptions with plain wording.
UPDATE authz.permissions SET description = 'Manage facility billing settings'
 WHERE permission = 'billing.manage';
UPDATE authz.permissions SET description = 'Manage the AI assistant prompts used at this facility'
 WHERE permission = 'ai.manage_prompts' AND COALESCE(description, '') = '';
UPDATE authz.permissions SET description = 'Run the AI assistant on a clinical task and keep a record of the run'
 WHERE permission = 'ai.record_execution' AND COALESCE(description, '') = '';
