require "rails_helper"

RSpec.describe Camerton::Controversial do
  let(:chat) { create(:chat, camerton_enabled: true) }

  def scored(title, *scores, chat: self.chat)
    release = create(:release, :resolved, artist: "Artist", title: title)
    scores.each { |score| create(:review, chat: chat, release: release, score: score) }
    release
  end

  def controversial
    described_class.new(chat: chat).text
  end

  it "lists releases by the spread of their scores, widest first, ties going to more scores" do
    scored("Split", 1, 10, 1, 10)
    scored("Split, fewer", 1, 10, 1, 10, 5)
    scored("Mild", 6, 7, 8)
    scored("Split, more", 1, 10, 1, 10, 1, 10)

    expect(controversial).to eq(<<~TEXT.strip)
      ⚖️ Суперечливі (де оцінки розійшлись найбільше):

      1. 🎵 Artist — Split, more · 1–10, середня 5.5 (6 оцінок)
      2. 🎵 Artist — Split · 1–10, середня 5.5 (4 оцінки)
      3. 🎵 Artist — Split, fewer · 1–10, середня 5.4 (5 оцінок)
      4. 🎵 Artist — Mild · 6–8, середня 7 (3 оцінки)
    TEXT
  end

  it "needs three scores that differ, and ignores replies that weren't reviews and other chats" do
    scored("Two", 1, 10)
    scored("Unanimous", 7, 7, 7)
    create(:review, chat: chat, release: scored("Not reviews", 1, 10), score: nil)
    scored("Elsewhere", 1, 5, 10, chat: create(:chat))

    expect(controversial).to eq("⚖️ Суперечливі:\n\nПоки нема релізів з 3 і більше оцінками, де б оцінки розійшлись.")
  end

  it "shows ten releases at most" do
    11.times { |index| scored("Song #{index}", 2, 5, 9) }

    expect(controversial.lines.count { |line| line.match?(/\A\d+\. /) }).to eq(10)
  end
end
