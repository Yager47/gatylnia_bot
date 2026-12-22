require "rails_helper"

RSpec.describe Gatylnia::YearRecapAi do
  let(:completions) { double("completions") }
  let(:client) { double("OpenAI::Client", chat: double(completions: completions)) }
  let(:chat) { create(:chat) }
  let(:olya) { create(:user, first_name: "Оля", last_name: nil) }
  let(:petro) { create(:user, first_name: "Петро", last_name: nil) }

  let(:inputs) { [] }

  def member(user)
    { "user_id" => user.id, "gatos" => 301, "gato_record" => { "date" => "2026-03-02", "total" => 4 }, "gato_streak" => 16,
      "coffee" => 98, "push_ups" => 2, "points" => 24_100 }
  end

  let(:data) do
    {
      "year" => 2026, "winner_ids" => [ olya.id ], "members" => [ member(olya), member(petro) ],
      "titles" => [ { "code" => "night_gato", "user_ids" => [ olya.id ], "value" => 7 } ]
    }
  end

  def model_returns(*contents)
    responses = contents.map { |content| double(choices: [ double(message: double(content: content)) ]) }
    allow(completions).to receive(:create) do |params|
      inputs << JSON.parse(params[:messages].last[:content])
      responses.size > 1 ? responses.shift : responses.first
    end
  end

  it "gives the model each member's numbers and titles, and adds its lines" do
    model_returns(JSON.generate(title: " Барон ", horoscope: "h", roast: "r"))

    described_class.new(chat: chat, client: client).add(data)

    expect(data["members"].first).to include("title" => "Барон", "horoscope" => "h", "roast" => "r")
    expect(inputs.size).to eq(2)
    expect(inputs.first).to eq(
      "year" => 2026, "next_year" => 2027, "name" => "Оля", "gatun_of_the_year" => true, "gatos" => 301, "most_gatos_in_a_day" => 4,
      "longest_streak_days" => 16, "coffees" => 98, "push_up_sets" => 2, "zhmykhcoins" => 24_100, "titles" => { "Нічний гатун" => 7 },
      "already_written" => []
    )
    expect(inputs.last).to include("name" => "Петро", "gatun_of_the_year" => false, "titles" => {},
      "already_written" => [ { "title" => "Барон", "roast" => "r", "horoscope" => "h" } ])
  end

  it "leaves the lines out for a member the model fails for, and goes on" do
    model_returns("not json", JSON.generate(title: "t", horoscope: "h", roast: "r"))

    described_class.new(chat: chat, client: client).add(data)

    expect(data["members"].map { |row| row["roast"] }).to eq([ nil, "r" ])
  end
end
