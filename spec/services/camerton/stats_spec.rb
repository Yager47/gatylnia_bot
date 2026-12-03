require "rails_helper"

RSpec.describe Camerton::Stats do
  let(:chat) { create(:chat, camerton_enabled: true) }

  def stats
    described_class.new(chat: chat).text
  end

  it "counts releases once by kind, scores, reviewers and the busiest month in Kyiv time" do
    olya, petro = create_list(:user, 2)
    song = create(:release, :resolved)
    album = create(:release, :resolved, :album)
    imported = create(:release, :resolved)
    # 23:30 UTC on 31 Oct is 01:30 on 1 Nov in Kyiv.
    create(:release_share, chat: chat, release: song, shared_at: Time.utc(2026, 10, 31, 23, 30))
    create(:release_share, chat: chat, release: song, shared_at: Time.utc(2026, 11, 5))
    create(:release_share, chat: chat, release: album, shared_at: Time.utc(2026, 10, 3))
    create(:review, chat: chat, release: song, user: olya, score: 8)
    create(:review, chat: chat, release: song, user: petro, score: 5)
    create(:review, chat: chat, release: imported, user: olya, score: 10)
    create(:review, chat: chat, release: album, user: petro, score: nil)
    create(:release_share, chat: create(:chat), release: create(:release, :resolved))

    expect(stats).to eq(<<~TEXT.strip)
      📊 Статистика Камертона:

      Релізів: 3 (1 альбом, 2 пісні)
      Оцінок: 3 від 2 людей, середня 7.7
      Оцінено релізів: 2 з 3
      Найактивніший місяць: листопад 2026 (2 релізи скинули)
    TEXT
  end

  it "says so when nothing is scored yet, and when there's nothing at all" do
    expect(stats).to eq("📊 Статистика Камертона:\n\nЩе нема жодного релізу.")

    create(:release_share, chat: chat, release: create(:release, :resolved), shared_at: Time.utc(2026, 3, 10))

    expect(stats).to eq(<<~TEXT.strip)
      📊 Статистика Камертона:

      Релізів: 1 (1 пісня)
      Оцінок ще нема.
      Найактивніший місяць: березень 2026 (1 реліз скинули)
    TEXT
  end

  it "runs three queries however much is shared" do
    create(:review, chat: chat, release: create(:release_share, chat: chat).release, score: 7)
    queries = 0
    counter = ->(*, payload) { queries += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }

    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { stats }

    expect(queries).to eq(3)
  end
end
