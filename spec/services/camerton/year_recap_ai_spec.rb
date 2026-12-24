require "rails_helper"

RSpec.describe Camerton::YearRecapAi do
  let(:completions) { double("completions") }
  let(:client) { double("OpenAI::Client", chat: double(completions: completions)) }
  let(:chat) { create(:chat, camerton_enabled: true) }
  let(:olya) { create(:user, username: "olya", first_name: "Оля", last_name: nil, chats: [ chat ]) }
  let(:loved) { create(:release, :resolved, artist: "Burial", title: "Untrue") }
  let(:hated) { create(:release, :resolved, artist: "Nickelback", title: "Photograph") }

  def member(**overrides)
    {
      "user_id" => olya.id, "scores" => 2, "average" => 5.5,
      "favourite" => { "release_id" => loved.id, "score" => 10, "summary" => "каже, що шедевр" },
      "hated" => { "release_id" => hated.id, "score" => 1, "summary" => "каже, що кринж" },
      "top_artist" => nil, "top_styles" => [ { "name" => "Dubstep", "scores" => 2 } ],
      "longest_streak" => nil, "achievements" => { "count" => 3, "rarest_code" => "grumbler" },
      "change_of_mind" => { "release_id" => hated.id, "from" => 5, "to" => 1 }, "best_share" => nil
    }.merge(overrides)
  end

  def data(*members) = { "year" => 2026, "members" => members }

  def model_returns(*contents)
    responses = contents.map { |content| double(choices: [ double(message: double(content: content)) ]) }
    allow(completions).to receive(:create).and_return(*responses)
  end

  def reviewed(release, score:, summary:, at: Time.zone.local(2026, 6, 1, 12))
    share = create(:release_share, chat: chat, release: release, user: olya, shared_at: at)
    review = create(:review, chat: chat, release: release, user: olya, score: score, summary: summary)
    create(:review_message, review: review, release_share: share, sent_at: at)
  end

  def add(*members)
    described_class.new(chat: chat, client: client).add(data(*members))
  end

  it "adds each member's title, horoscope and roast, trimmed" do
    model_returns(JSON.generate(title: " Дабстеп-відлюдниця ", horoscope: " У 2027-му зірки радять Burial. ", roast: " Ти слухаєш Nickelback. "))

    result = add(member)

    expect(result["members"].sole).to include(
      "title" => "Дабстеп-відлюдниця", "horoscope" => "У 2027-му зірки радять Burial.", "roast" => "Ти слухаєш Nickelback."
    )
  end

  it "gives the model the member's numbers by name and their year's reviews, in the bot's voice" do
    reviewed(loved, score: 10, summary: "каже, що шедевр")
    reviewed(hated, score: 1, summary: "каже, що кринж")
    reviewed(create(:release, :resolved), score: 7, summary: "", at: Time.zone.local(2026, 6, 2))
    reviewed(create(:release, :resolved, title: "Old"), score: 2, summary: "старе", at: Time.zone.local(2025, 6, 1))
    model_returns(JSON.generate(title: "t", horoscope: "h", roast: "r"))

    add(member)

    expect(completions).to have_received(:create) do |params|
      expect(params[:model]).to eq(OpenAiClient::CHAT_MODEL)
      expect(params[:messages].first[:content]).to eq(AnswerFiles.text("lib/ai_prompt/v2.txt"))
      input = JSON.parse(params[:messages].last[:content])
      expect(input).to include(
        "year" => 2026, "next_year" => 2027, "name" => "Оля", "scores" => 2,
        "favourite" => { "release" => "Burial — Untrue", "score" => 10, "said" => "каже, що шедевр" },
        "least_liked" => { "release" => "Nickelback — Photograph", "score" => 1, "said" => "каже, що кринж" },
        "top_styles" => [ "Dubstep" ], "achievements" => 3,
        "biggest_change_of_mind" => { "release" => "Nickelback — Photograph", "from" => 5, "to" => 1 }
      )
      expect(input["reviews"]).to eq([
        { "release" => "Burial — Untrue", "score" => 10, "said" => "каже, що шедевр" },
        { "release" => "Nickelback — Photograph", "score" => 1, "said" => "каже, що кринж" }
      ])
    end
  end

  it "shows the model what the earlier members got, so nicknames don't repeat" do
    petro = create(:user, chats: [ chat ])
    model_returns(JSON.generate(title: "Барон", horoscope: "h", roast: "r"), JSON.generate(title: "t", horoscope: "h2", roast: "r2"))

    add(member, member("user_id" => petro.id))

    [ [], [ { title: "Барон", roast: "r", horoscope: "h" } ] ].each do |written|
      expect(completions).to have_received(:create).with(hash_including(messages: array_including(
        hash_including(content: a_string_ending_with(%("already_written":#{written.to_json}})))
      ))).once
    end
  end

  it "leaves all its lines out for a member the model fails for, and goes on with the rest" do
    petro = create(:user, chats: [ chat ])
    model_returns("not json", JSON.generate(title: "t", horoscope: "h", roast: "r"))

    result = add(member, member("user_id" => petro.id))

    expect(result["members"].map { |row| row.values_at("title", "horoscope", "roast") }).to eq([ [ nil, nil, nil ], %w[t h r] ])
  end

  it "leaves all its lines out when the model sends an empty one" do
    model_returns(JSON.generate(title: "t", horoscope: "h", roast: " "))

    expect(add(member)["members"].sole.values_at("title", "horoscope", "roast")).to eq([ nil, nil, nil ])
  end

  it "leaves all its lines out when OpenAI is down" do
    allow(completions).to receive(:create).and_raise(OpenAI::Errors::APIConnectionError.new(url: URI("https://api.openai.com")))

    expect(add(member)["members"].sole.values_at("title", "horoscope", "roast")).to eq([ nil, nil, nil ])
  end
end
