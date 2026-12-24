require "rails_helper"

RSpec.describe Zhmykhcoins::Announcement do
  let!(:gatylnia) { create(:chat, title: "Гатильня") }
  let!(:rozpach) { create(:chat, title: "Гурт & Ко", mode: :accountant, camerton_enabled: true) }
  let(:bank_ids) { "#{gatylnia.telegram_id},#{rozpach.telegram_id}" }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("ZHMYKHCOINS_BANK_CHAT_IDS").and_return(bank_ids)
    travel_to Time.zone.local(2026, 12, 31, 11)
  end

  def text(winners: [ "Петро" ])
    described_class.new(chat: gatylnia, winners: winners).text
  end

  it "is due with the 2026 recap, until the new rules start" do
    expect([ 2025, 2026 ].map { |year| described_class.due?(year) }).to eq([ false, true ])
    travel_to Time.zone.local(2027, 1, 1)
    expect(described_class.due?(2026)).to be(false)
  end

  it "tells every change, with the numbers and chats filled in" do
    expect(text).to include(
      "Опівночі кожен починає з <b>1000</b>, а Гатун року, Петро, з <b>2000</b>.",
      "«Гатильня» і «Гурт &amp; Ко» тепер мають спільний баланс.",
      "Перші 100 на день безкоштовно",
      "<b>Музика в «Гурт &amp; Ко».</b> Новий трек +10, альбом +20 (до 3 на день). Оцінка чужої пісні +20, альбому +50 (до 5 на день).",
      "до 150 за одну. А найзневаженіший камертон тижня втрачає 25.",
      "Дуелі (працює вже зараз).</b> Напиши «дуель 300» (або будь-яку бажану суму)"
    )
  end

  it "names everyone tied for Гатун року, escaped, and nobody when there's none" do
    expect(text(winners: [ "Петро", "<Оля>" ])).to include("а Гатуни року, Петро, &lt;Оля&gt;, з <b>2000</b>")
    expect(text(winners: [])).to include("починає з <b>1000</b>.")
  end

  it "counts as sent as soon as a recap has posted it, before the recap is over" do
    parts = [ { "text" => "🚽" }, described_class.new(chat: gatylnia, winners: []).part, { "text" => "🎆" } ]
    delivery = gatylnia.year_recap_deliveries.create!(year: 2026, parts: parts, sent_count: 1)
    rozpach.year_recap_deliveries.create!(year: 2026, parts: [ { "text" => "🎧" } ], sent_count: 1)
    expect(described_class.sent_to?([ gatylnia, rozpach ])).to be(false)

    delivery.update!(sent_count: 2)
    expect(described_class.sent_to?([ gatylnia, rozpach ])).to be(true)
    expect(described_class.sent_to?([ rozpach ])).to be(false)
  end

  context "when the chat shares its bank with no other" do
    let(:bank_ids) { nil }

    it "leaves out the bank, and the music where Camerton is off" do
      expect(text).not_to match(/банк|Музика|Ачівки/)
    end
  end
end
