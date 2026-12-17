defmodule VerscientaNews.Blocks.WellnessCallout do
  @moduledoc """
  Wellness callout block — Codex-gated visual for TCM/Ayurveda tips, herbal
  cautions, and mindfulness prompts. Renders as a token-driven card with
  ember accent, stays accessible in light/dark.

  `variant` is one of #{inspect(~w[tip caution recipe practice])}; anything
  else renders as `tip`. The block DSL has no value constraint, so render
  enforces it.
  """
  use Kiln.Block

  @variants ~w[tip caution recipe practice]

  block :wellness_callout do
    field :variant, :string, default: "tip"
    field :title, :string
    field :body, :string, required: true
    field :category, :string
  end

  @impl Kiln.Block.Renderer
  def label, do: "Wellness callout"

  @impl Kiln.Block.Renderer
  def icon, do: "hero-heart"

  @impl Kiln.Block.Renderer
  def description, do: "A tip, caution, recipe or practice set apart from the article text"

  # Plain-var heads, not `%__MODULE__{}`: the struct is built at
  # @before_compile, so it isn't available when these heads compile.
  @impl Kiln.Block.Renderer
  def render(block, :web) do
    variant_class =
      case variant(block) do
        "caution" -> "border-warning/30 bg-warning/10"
        "recipe" -> "border-success/20 bg-success/5"
        "practice" -> "border-primary/20 bg-primary/5"
        "tip" -> "border-base-content/10 bg-base-200/50"
      end

    title_html =
      case block.title do
        title when title in [nil, ""] -> ""
        title -> [~s(<strong class="block text-sm font-semibold">), esc(title), "</strong>"]
      end

    [
      ~s(<aside class="card p-4 ),
      variant_class,
      ~s( border my-4">),
      title_html,
      ~s(<p class="text-sm leading-relaxed text-base-content/80">),
      esc(block.body || ""),
      "</p></aside>"
    ]
  end

  def render(block, :json),
    do: %{
      "_type" => "wellness_callout",
      "variant" => variant(block),
      "title" => block.title,
      "body" => block.body,
      "category" => block.category
    }

  def render(_block, :json_ld), do: nil
  def render(_block, _surface), do: nil

  @impl Kiln.Block.Renderer
  def search_text(block),
    do: [block.title, block.body] |> Enum.reject(&(&1 in [nil, ""])) |> Enum.join(" ")

  defp variant(block), do: if(block.variant in @variants, do: block.variant, else: "tip")

  defp esc(value), do: value |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
end
