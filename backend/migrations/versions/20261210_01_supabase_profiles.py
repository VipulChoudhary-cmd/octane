"""Independent local profiles mapped uniquely to Supabase Auth subjects."""

from alembic import op

revision = "20261210_01"
down_revision = "20260927_01"
branch_labels = None
depends_on = None


def upgrade() -> None:
    # Remove only the old profile -> mock auth.users FK, keeping every user ID
    # and all report/station/image foreign keys and data unchanged.
    op.execute("""
        DO $$ DECLARE fk RECORD; BEGIN
            FOR fk IN SELECT conname FROM pg_constraint
                WHERE conrelid = 'public.users'::regclass AND contype = 'f'
                AND confrelid = to_regclass('auth.users')
            LOOP EXECUTE format('ALTER TABLE public.users DROP CONSTRAINT %I', fk.conname);
            END LOOP;
        END $$;
    """)
    op.execute("ALTER TABLE users ADD COLUMN IF NOT EXISTS supabase_user_id UUID")
    op.execute("CREATE UNIQUE INDEX IF NOT EXISTS uq_users_supabase_user_id ON users (supabase_user_id)")
    op.execute("ALTER TABLE users ALTER COLUMN id SET DEFAULT uuid_generate_v4()")


def downgrade() -> None:
    raise RuntimeError("Identity mapping is forward-only; restore a database backup to roll back")
