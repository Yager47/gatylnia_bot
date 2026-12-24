require "rails_helper"

RSpec.describe StartYearRecapJob do
  let(:chat) { create(:chat, camerton_enabled: true) }
  let(:test_chat) { create(:chat) }

  before do
    allow_any_instance_of(Camerton::YearRecapAi).to receive(:add) do |_ai, data|
      data["members"].each { |member| member.merge!("roast" => "Підкол.", "horoscope" => "Прогноз.") }
      data
    end
    user = create(:user, chats: [ chat ])
    release = create(:release, :resolved)
    share = create(:release_share, chat: chat, release: release, user: user, shared_at: 1.day.ago, announced_at: 1.day.ago)
    review = create(:review, chat: chat, release: release, user: user, score: 8)
    create(:review_message, review: review, release_share: share, sent_at: 1.day.ago)
  end

  it "renders the recap, stores its numbers and starts sending it" do
    described_class.perform_now(chat, chat, Time.current.year, "camerton")

    delivery = YearRecapDelivery.sole
    expect(delivery).to have_attributes(chat: chat, year: Time.current.year, sent_count: 0)
    expect(delivery.parts.first["text"]).to start_with("🎧 Камертон-#{Time.current.year}")
    expect(YearRecap.sole).to have_attributes(chat: chat, year: Time.current.year)
    expect(YearRecap.sole.data.dig("totals", "scores")).to eq(1)
    expect(YearRecap.sole.data["members"].sole).to include("roast" => "Підкол.")
    expect(delivery.parts.pluck("text")).to include(a_string_including("🔥 Підкол."))
    expect(SendYearRecapPartJob).to have_been_enqueued.with(delivery, 0)
  end

  it "sends a rehearsal to the target chat and stores nothing" do
    described_class.perform_now(test_chat, chat, Time.current.year, "camerton")

    expect(YearRecapDelivery.sole.chat).to eq(test_chat)
    expect(YearRecap.count).to eq(0)
  end

  it "keeps the discussions saved ahead, and shows them in a rehearsal too" do
    discussion = { "place" => 1, "topic" => "Матриця", "started_at" => "2026-03-03T10:00", "messages" => 54, "agreement" => 10, "summary" => "Коротко." }
    YearRecap.record!(chat, Time.current.year, { "discussions" => [ discussion ] })

    described_class.perform_now(test_chat, chat, Time.current.year, "camerton")
    described_class.perform_now(chat, chat, Time.current.year, "camerton")

    expect(YearRecap.sole.data).to include("discussions" => [ discussion ], "totals" => a_kind_of(Hash))
    expect(YearRecapDelivery.all.map { |delivery| delivery.parts.pluck("text").compact.grep(/Матриця/).size }).to eq([ 1, 1 ])
  end

  it "does nothing while a run is still sending in the chat, the AI included" do
    described_class.perform_now(chat, chat, Time.current.year, "camerton")
    expect_any_instance_of(Camerton::YearRecapAi).not_to receive(:add)
    described_class.perform_now(chat, chat, Time.current.year, "camerton")

    expect(YearRecapDelivery.count).to eq(1)
    expect(SendYearRecapPartJob).to have_been_enqueued.once
  end

  describe "гатильня" do
    let(:gatylnia) { create(:chat) }
    let(:band) { create(:chat, title: "Гурт", telegram_id: "-1009999999999", mode: :accountant) }
    let(:olya) { create(:user, chats: [ gatylnia ]) }

    around do |example|
      saved = ENV["YEAR_RECAP_POINTS_CHAT_ID"]
      example.run
    ensure
      ENV["YEAR_RECAP_POINTS_CHAT_ID"] = saved
    end

    before do
      allow_any_instance_of(Gatylnia::YearRecapAi).to receive(:add) do |_ai, data|
        data["members"].each { |member| member.merge!("title" => "Барон", "roast" => "Підкол.", "horoscope" => "Прогноз.") }
        data
      end
      10.times { |hours| create(:entry, chat: gatylnia, user: olya, created_at: (hours + 1).hours.ago) }
      create(:point, chat: band, user: olya, amount: 300)
    end

    it "adds the other chat's жмихкоїни, with the гатильня's AI lines" do
      ENV["YEAR_RECAP_POINTS_CHAT_ID"] = band.telegram_id
      described_class.perform_now(gatylnia, gatylnia, Time.current.year, "gatylnia")

      expect(YearRecap.sole.data.dig("points", "changes")).to eq([ { "user_id" => olya.id, "total" => 300 } ])
      expect(YearRecapDelivery.sole.parts.first["text"]).to start_with("🚽 Гатильня-")
      expect(YearRecapDelivery.sole.parts.pluck("text")).to include(a_string_including("🔥 Підкол."))
      expect(YearRecapDelivery.sole.parts.pluck("text")).to include(a_string_including("разом із чатом «Гурт»"))
    end

    it "counts only the chat's own without the variable" do
      ENV["YEAR_RECAP_POINTS_CHAT_ID"] = nil

      described_class.perform_now(gatylnia, gatylnia, Time.current.year, "gatylnia")

      expect(YearRecap.sole.data["points"]).to include("chat_ids" => [ gatylnia.id ], "changes" => [])
    end
  end
end
