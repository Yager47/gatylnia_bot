require "rails_helper"

RSpec.describe Achievements::Rules::LongCritic do
  subject(:rule) { described_class.new(code: "long_critic", title: "Розгорнутий критик") }

  let(:chat) { create(:chat) }
  let(:olya) { create(:user) }
  let(:petro) { create(:user) }
  let(:now) { Time.zone.local(2026, 10, 21, 12) }
  let(:week) { Achievements::Period.current(:week, now: now) }

  # A scored review whose messages have these texts, the first sent at `at`.
  def review(user, *texts, at: now, chat: self.chat)
    share = create(:release_share, chat: chat, shared_at: at - 1.hour)
    review = create(:review, chat: chat, release: share.release, user: user, score: 7)
    texts.each_with_index do |text, index|
      create(:review_message, review: review, release_share: share, sent_at: at + index.minutes, text: text)
    end
  end

  it "counts each member's reviews of 200+ characters across all their messages this week, in this chat" do
    review(olya, "а" * 150, "б" * 50)
    review(olya, "в" * 200, at: now - 1.day)
    review(olya, "г" * 200, at: now - 3.days) # last week
    review(olya, "ґ" * 200, chat: create(:chat))
    review(petro, "д" * 199)
    review(petro, "е" * 200)

    expect(rule.levels(chat, week)).to eq(olya.id => 2, petro.id => 1)
    expect(rule.winner_ids(chat, week)).to contain_exactly(olya.id, petro.id)
    expect(rule.goal).to be_nil
  end

  it "announces the first long review as the achievement and every next one with the week's count" do
    expect(rule.line(:awarded, "@olya", 1)).to eq("🏆 @olya отримує ачівку «Розгорнутий критик»: оцінка від 200 символів цього тижня")
    expect(rule.line(:leveled, "@olya", 2)).to eq("📝 @olya знову розписує: 2 оцінки від 200 символів цього тижня")
    expect(rule.line(:leveled, "@olya", 5)).to eq("📝 @olya знову розписує: 5 оцінок від 200 символів цього тижня")
    expect(rule.line(:revoked, "@olya", nil)).to eq("↩️ @olya втрачає ачівку «Розгорнутий критик»: оцінок від 200 символів цього тижня не лишилось")
  end
end
