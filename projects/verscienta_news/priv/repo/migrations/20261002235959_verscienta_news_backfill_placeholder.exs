defmodule KilnCMS.Repo.Migrations.VerscientaNewsBackfillPlaceholder do
  @moduledoc """
  A placeholder `articles` table for Kiln's `20261003000000_backfill_reference_links`.

  That core data migration walks the table of every registered content type
  (`KilnCMS.CMS.ContentLinks.Backfill`), so on a fresh database it fails with
  `undefined_table` for any overlay whose tables are created later than it.
  The overlay's real tables can't be dated earlier: they use functions core
  migrations add in November 2026 (`kiln_han_runs`,
  `kiln_reporting_strip_snapshots`).

  This creates an empty table with the three columns the backfill reads, only
  when no `articles` table exists, and marks it with a comment.
  `VerscientaNewsDropBackfillPlaceholder` drops it right after the backfill,
  only if it still carries the mark, so a real `articles` table is never
  touched. Remove both once Kiln's backfill skips missing tables.
  """
  use Ecto.Migration

  def up do
    execute("""
    DO $$
    BEGIN
      IF to_regclass('public.articles') IS NULL THEN
        CREATE TABLE public.articles (id uuid PRIMARY KEY, org_id uuid, custom_fields jsonb);
        COMMENT ON TABLE public.articles IS 'verscienta_news:backfill_placeholder';
      END IF;
    END
    $$
    """)
  end

  def down, do: :ok
end
