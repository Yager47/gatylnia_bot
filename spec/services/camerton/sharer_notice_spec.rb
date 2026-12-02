require "rails_helper"

RSpec.describe Camerton::SharerNotice do
  let(:chat) { create(:chat) }
  let(:release) { create(:release) }
  let(:reviewer) { create(:user, username: "reviewer") }
  let(:review) { create(:review, chat: chat, release: release, user: reviewer, score: 7) }

  def share_by(user, chat: self.chat, shared_at: Time.current)
    create(:release_share, chat: chat, release: release, user: user, shared_at: shared_at)
  end

  def sent
    fake_telegram.sent_messages
  end

  it "replies to the review's latest message, mentioning the sharer" do
    share = share_by(create(:user, username: "olya"))
    create(:review_message, review: review, release_share: share, telegram_message_id: 100, sent_at: 2.days.ago)
    create(:review_message, review: review, release_share: share, telegram_message_id: 101, sent_at: 1.hour.ago)

    described_class.new(review).call

    expect(sent.sole).to include(chat_id: chat.telegram_id, text: "@olya, твій реліз оцінили на 7/10 👍", parse_mode: "HTML")
    expect(sent.sole[:reply_parameters].message_id).to eq(101)
    expect(chat.messages.assistant.sole.content).to eq("@olya, твій реліз оцінили на 7/10 👍")
  end

  it "mentions only whoever shared the release here first" do
    share_by(create(:user, username: "elsewhere"), chat: create(:chat), shared_at: 3.days.ago)
    share = share_by(create(:user, username: "ivan"), shared_at: 1.day.ago)
    share_by(create(:user, username: "olya"), shared_at: 2.days.ago)
    create(:review_message, review: review, release_share: share)

    described_class.new(review).call

    expect(sent.sole[:text]).to eq("@olya, твій реліз оцінили на 7/10 👍")
  end

  it "mentions whoever imported the release before its first share" do
    importer = create(:user, username: "importer")
    create(:review, chat: chat, release: release, user: importer, score: 9, scored_at: 3.days.ago, source: :spreadsheet)
    share = share_by(create(:user, username: "olya"), shared_at: 1.day.ago)
    create(:review_message, review: review, release_share: share)

    described_class.new(review).call

    expect(sent.sole[:text]).to eq("@importer, твій реліз оцінили на 7/10 👍")
  end

  it "stays quiet when the reviewer shared it first, even if others shared it later" do
    share_by(reviewer, shared_at: 2.days.ago)
    share = share_by(create(:user, username: "olya"), shared_at: 1.day.ago)
    create(:review_message, review: review, release_share: share)

    described_class.new(review).call

    expect(sent).to be_empty
  end

  it "mentions a sharer without a username with an escaped link" do
    share = share_by(create(:user, username: nil, telegram_id: "777", first_name: "<Іван & Co>", last_name: nil))
    create(:review_message, review: review, release_share: share)
    review.update!(score: 10)

    described_class.new(review).call

    expect(sent.sole[:text]).to eq(%(<a href="tg://user?id=777">&lt;Іван &amp; Co&gt;</a>, твій реліз оцінили на 10/10 🔥))
  end

  it "stays quiet when the reviewer is the only sharer" do
    create(:review_message, review: review, release_share: share_by(reviewer))

    described_class.new(review).call

    expect(sent).to be_empty
  end

  it "stays quiet without a score" do
    create(:review_message, review: review, release_share: share_by(create(:user)))
    review.update!(score: nil)

    described_class.new(review).call

    expect(sent).to be_empty
  end

  it "only logs a failure and keeps no assistant message" do
    create(:review_message, review: review, release_share: share_by(create(:user)))
    allow(fake_telegram).to receive(:send_message).and_raise(Faraday::ConnectionFailed, "Telegram unreachable")
    allow(Rails.logger).to receive(:warn)

    expect { described_class.new(review).call }.not_to raise_error
    expect(Rails.logger).to have_received(:warn).with(/Telegram unreachable/)
    expect(chat.messages.assistant).to be_empty
  end
end
