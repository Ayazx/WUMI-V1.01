-- Evidence-critic finding: the three seeded processor rows carried verified_at = now() at migration
-- time, which states that a human checked the vendor claims when nobody did. An unverified register
-- with a fake inspection date is worse than an empty one. A date appears only when a person checks
-- the row and sets it deliberately.
update public.processors set verified_at = null where verified_at is not null;
