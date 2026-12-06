"""Prove chair contention with two PostgreSQL sessions.

Use a disposable local Docker database named wumi_erp_race with migration 224
installed. The harness commits synthetic rows and leaves them for inspection.
Recreate that disposable database before another run.
"""
from pathlib import Path
import json
import subprocess
import time

TEST = Path(__file__).resolve().parents[1] / "dental_resource_scheduling_test.sql"
PSQL = [
    "docker", "exec", "-i", "supabase_db_wumi-health", "psql", "-XqtA",
    "-v", "ON_ERROR_STOP=1", "-U", "supabase_admin", "-d", "wumi_erp_race",
]


def run(sql):
    return subprocess.check_output(PSQL, input=sql, text=True, timeout=15).strip()


def booking(actor, dentist, assistant):
    return f"""
SET LOCAL ROLE authenticated;
SET LOCAL statement_timeout = '12s';
SET LOCAL application_name = 'wumi-dental-race-{actor}';
SET LOCAL request.jwt.claims = '{{"sub":"25240000-0000-0000-0000-00000000000{actor}","role":"authenticated"}}';
SELECT public.api_book_dental_appointment(
  'f5240000-0000-0000-0000-000000000001', 'b5240000-0000-0000-0000-000000000001',
  'c5240000-0000-0000-0000-00000000000{dentist}', 'e5240000-0000-0000-0000-000000000001',
  'e5240000-0000-0000-0000-00000000000{assistant}', '2054-12-09 09:00+05', '2054-12-09 09:30+05',
  'a5240000-0000-0000-0000-00000000000{actor}'
);
"""


def main():
    assert run("SELECT current_database();") == "wumi_erp_race"
    sql = TEST.read_text()
    fixture = sql[sql.index("INSERT INTO auth.users"):sql.index("SELECT set_config")]
    if not run("SELECT name FROM public.facilities WHERE id = 'f5240000-0000-0000-0000-000000000001';"):
        run("BEGIN;\n" + fixture + "\nCOMMIT;")
    assert run("SELECT count(*) FROM public.appointments WHERE organization_id = 'f5240000-0000-0000-0000-000000000001';") == "0"

    with subprocess.Popen(PSQL, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as first:
        first.stdin.write("BEGIN;\n" + booking(1, 1, 2))
        first.stdin.flush()
        winner = json.loads(first.stdout.readline())
        assert winner.get("ok") is True, winner

        with subprocess.Popen(PSQL, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as second:
            second.stdin.write("BEGIN;\n" + booking(3, 2, 4) + "\nCOMMIT;\n")
            second.stdin.close()
            lock_wait = False
            deadline = time.monotonic() + 8
            while time.monotonic() < deadline and second.poll() is None:
                lock_wait = run("""
SELECT EXISTS(
  SELECT 1 FROM pg_stat_activity WHERE application_name = 'wumi-dental-race-3' AND wait_event_type = 'Lock'
);
""") == "t"
                if lock_wait:
                    break
                time.sleep(0.05)
            first.stdin.write("COMMIT;\n")
            first.stdin.close()
            assert first.wait(timeout=10) == 0
            loser = json.loads(second.stdout.readline())
            assert second.wait(timeout=10) == 0
            assert lock_wait, "The second session never waited on the uncommitted booking"
            assert loser.get("ok") is False and loser.get("reason") == "slot_taken", loser
            assert loser["alternatives"][0]["start_local"] == "09:30", loser

    counts = run("""
SELECT jsonb_build_object(
  'appointments', (SELECT count(*) FROM public.appointments WHERE organization_id = 'f5240000-0000-0000-0000-000000000001'),
  'active_reservations', (SELECT count(*) FROM public.dental_reservations WHERE organization_id = 'f5240000-0000-0000-0000-000000000001' AND active)
);
""")
    assert json.loads(counts) == {"appointments": 1, "active_reservations": 1}, counts
    print(json.dumps({
        "fixture": "synthetic and local",
        "same_chair": True,
        "distinct_practitioners_and_assistants": True,
        "loser_waited_on_lock": True,
        "winning_bookings": 1,
        "losing_response": "slot_taken",
        "first_alternative_local_time": "09:30",
        **json.loads(counts),
    }, indent=2))


if __name__ == "__main__":
    main()
