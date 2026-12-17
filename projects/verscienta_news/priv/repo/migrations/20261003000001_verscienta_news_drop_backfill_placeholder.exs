defmodule KilnCMS.Repo.Migrations.VerscientaNewsDropBackfillPlaceholder do
  @moduledoc """
  Drops the placeholder `VerscientaNewsBackfillPlaceholder` made for Kiln's
  reference-link backfill, only if the table still carries its mark. The real
  `articles` table comes from `add_verscienta_news_articles`.
  """
  use Ecto.Migration

  def up do
    execute("""
    DO $$
    BEGIN
      IF to_regclass('public.articles') IS NOT NULL
         AND obj_description('public.articles'::regclass, 'pg_class') = 'verscienta_news:backfill_placeholder' THEN
        DROP TABLE public.articles;
      END IF;
    END
    $$
    """)
  end

  def down, do: :ok
end
