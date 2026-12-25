require "rails_helper"

RSpec.describe Gatylnia::GatoWords do
  def words(rows) = described_class.new(rows).to_h

  it "takes a word in any case as one, and skips a gato without a message" do
    result = words([ [ 1, "Гатю" ], [ 2, "гатю" ], [ 1, "сру" ], [ 1, nil ], [ 1, "" ] ])

    expect(result).to include("different" => 2, "top" => [ { "word" => "гатю", "total" => 2 }, { "word" => "сру", "total" => 1 } ])
  end

  it "keeps the top 5, ties in alphabetical order" do
    result = words(%w[сру какаю гатю погатив насрав дріщу сру].map { |word| [ 1, word ] })

    expect(result["different"]).to eq(6)
    expect(result["top"].pluck("word")).to eq(%w[сру гатю дріщу какаю насрав])
  end

  it "has the favourite word of everyone with 10 gatos, the most devoted first" do
    rows = [ [ 1, "гатю" ] ] * 6 + [ [ 1, "сру" ] ] * 5 + [ [ 2, "Какаю" ] ] * 10 + [ [ 3, "сру" ] ] * 9

    expect(words(rows)["members"]).to eq([
      { "user_id" => 2, "favourite" => "какаю", "share" => 100, "different" => 1 },
      { "user_id" => 1, "favourite" => "гатю", "share" => 55, "different" => 2 }
    ])
  end

  it "is empty without gatos" do
    expect(words([])).to eq("different" => 0, "top" => [], "members" => [])
  end
end
