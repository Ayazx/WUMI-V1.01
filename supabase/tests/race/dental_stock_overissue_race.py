"""Exercise a disposable, dental-enabled wumi_erp_stock database with synthetic seed only."""

import json
import subprocess
import uuid

CONTAINER = "supabase_db_wumi-health"
DB = "wumi_erp_stock"
ORG = "00000000-0000-0000-0000-0000000000c1"
CMD = ["docker", "exec", "-i", CONTAINER, "psql", "-XAtq", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", DB]

def run(statement):
    return subprocess.run(CMD, input=statement, text=True, check=True, capture_output=True).stdout.strip()

assert run("SELECT current_database();") == DB
actor = str(uuid.UUID(run("SELECT id FROM auth.users WHERE email='clinic.admin@wumihealth.dev';")))
nonce = uuid.uuid4().hex[:12]
claims = f"SET LOCAL ROLE authenticated; SELECT set_config('request.jwt.claims','{{\"sub\":\"{actor}\",\"role\":\"authenticated\",\"aal\":\"aal2\"}}',true) \\gset"
receipt = str(uuid.UUID(run(rf"""
BEGIN;
{claims}
SELECT public.api_add_dental_stock_item('{ORG}','RACE-{nonce}','Synthetic race material','kit',0)->>'item_id' AS item_id \gset
SELECT public.api_create_dental_purchase('{ORG}',:'item_id','Synthetic supplier','SYNTH-{nonce}',5,1.00)->>'purchase_id' AS purchase_id \gset
SELECT public.api_receive_dental_stock('{ORG}',:'purchase_id','BATCH-{nonce}','REC-{nonce}',current_date+3,5,'{uuid.uuid4()}')->>'lot_id';
COMMIT;
""")))

def issue(quantity):
    return f"SELECT public.api_use_dental_stock('{ORG}','{receipt}',{quantity},'procedure','{uuid.uuid4()}')->>'ok';"

with subprocess.Popen(CMD, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) as first:
    first.stdin.write(f"BEGIN;\n{claims}\n{issue(4)}\n")
    first.stdin.flush()
    assert first.stdout.readline().strip() == "true"
    with subprocess.Popen(CMD, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) as second:
        second.stdin.write(f"SET application_name = 'dental-stock-race';\nBEGIN;\n{claims}\n{issue(2)}\nCOMMIT;\n")
        second.stdin.close()
        waiting = False
        for _ in range(30):
            if run("SELECT EXISTS (SELECT FROM pg_stat_activity WHERE application_name='dental-stock-race' AND wait_event_type='Lock');") == "t":
                waiting = True
                break
        assert waiting, "Second verified issuer should wait on the first issuer's lot row"
        first.stdin.write("COMMIT;\n")
        first.stdin.close()
        assert first.wait(timeout=20) == 0
        assert second.wait(timeout=20) != 0
        assert "insufficient_stock" in second.stderr.read()

remaining, movements = run(f"""
SELECT remaining,(SELECT count(*) FROM public.dental_stock_usage WHERE lot_id='{receipt}')
FROM public.dental_stock_lots WHERE id='{receipt}';
""").split("|")
assert (remaining, movements) == ("1", "1")
print(json.dumps({"same_lot": True, "second_issue_waited": True, "first_issue_committed": True,
                  "second_issue": "insufficient_stock", "remaining_units": int(remaining), "recorded_issues": int(movements)}, indent=2))
