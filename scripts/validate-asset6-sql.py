from pathlib import Path
from pglast import parse_sql

ROOT = Path(__file__).resolve().parents[1]
MIGRATIONS = [
    "supabase/migrations/20261211010000_asset6_delivery_schema_stage_a.sql",
    "supabase/migrations/20261211020000_asset6_delivery_authorization_stage_b.sql",
    "supabase/migrations/20261211030000_asset6_delivery_file_lifecycle_stage_c.sql",
    "supabase/migrations/20261211040000_asset6_delivery_invitations_stage_d.sql",
    "supabase/migrations/20261211050000_asset6_billing_reconciliation_stage_e.sql",
]

for relative_path in MIGRATIONS:
    path = ROOT / relative_path
    parse_sql(path.read_text(encoding="utf-8"))
    print(f"SQL syntax OK: {relative_path}")
