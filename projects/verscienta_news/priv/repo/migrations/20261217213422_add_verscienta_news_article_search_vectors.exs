defmodule KilnCMS.Repo.Migrations.AddVerscientaNewsArticleSearchVectors do
  @moduledoc """
  Trigger-maintained `search_vector` column for the `articles` table added in
  `add_verscienta_news_articles` — see `KilnCMS.Migrations` for why
  `mix ash.codegen` cannot generate it.
  """
  use Ecto.Migration

  import KilnCMS.Migrations

  @tables ~w(articles)

  def up do
    Enum.each(@tables, &add_search_vector/1)
  end

  def down do
    Enum.each(@tables, &drop_search_vector/1)
  end
end
