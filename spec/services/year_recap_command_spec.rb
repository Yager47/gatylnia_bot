require "rails_helper"

RSpec.describe YearRecapCommand do
  let(:now) { Time.zone.local(2026, 12, 31, 11) }
  let(:chat) { create(:chat, telegram_id: "-1001111111111", camerton_enabled: true) }
  let(:owner) { create(:user, telegram_id: "777", chats: [ chat ]) }
  let(:test_chat) { create(:chat, telegram_id: "-1002222222222") }

  around do |example|
    with_env("YEAR_RECAP_OWNER_ID" => "777", "YEAR_RECAP_TEST_CHAT_ID" => "-1002222222222", "YEAR_RECAP_SOURCE_CHAT_ID" => "-1001111111111") do
      example.run
    end
  end

  # Sets the variables for the block, then puts back what was there.
  def with_env(values)
    saved = values.keys.index_with { |key| ENV[key] }
    values.each { |key, value| ENV[key] = value }
    yield
  ensure
    saved.each { |key, value| ENV[key] = value }
  end

  def run(command, in_chat: chat, by: owner)
    described_class.new(command: command, chat: in_chat, user: by, now: now).call
  end

  it "queues the chat's recap of this year, replying nothing itself" do
    expect(run("підсумки року камертон")).to eq(Response::STOP)
    expect(StartYearRecapJob).to have_been_enqueued.with(chat, chat, 2026, "camerton")
  end

  it "takes a past year" do
    run("підсумки року камертон 2025")

    expect(StartYearRecapJob).to have_been_enqueued.with(chat, chat, 2025, "camerton")
  end

  it "refuses a year that hasn't started" do
    expect(run("підсумки року камертон 2027")).to eq("2027 ще не настав.")
    expect(StartYearRecapJob).not_to have_been_enqueued
  end

  it "builds the rehearsal chat's recap from the source chat" do
    run("підсумки року камертон", in_chat: test_chat)

    expect(StartYearRecapJob).to have_been_enqueued.with(test_chat, chat, 2026, "camerton")
  end

  it "doesn't exist for anyone but the owner" do
    expect(run("підсумки року камертон", by: create(:user, telegram_id: "888"))).to be_nil
    expect(StartYearRecapJob).not_to have_been_enqueued
  end

  it "doesn't exist without an owner set" do
    with_env("YEAR_RECAP_OWNER_ID" => nil) do
      expect(run("підсумки року камертон")).to be_nil
    end
  end

  it "ignores other commands" do
    expect(run("підсумки року")).to be_nil
    expect(run("підсумки року камертон за все")).to be_nil
  end

  it "needs Camerton on in the chat it reads" do
    chat.update!(camerton_enabled: false)

    expect(run("підсумки року камертон")).to eq("Камертон тут не увімкнений.")
    expect(run("підсумки року камертон", in_chat: test_chat)).to eq("Камертон тут не увімкнений.")
  end

  it "doesn't start a second run while one is still sending" do
    YearRecapDelivery.create!(chat: chat, year: 2026, parts: [ { "text" => "a" } ], updated_at: now)

    expect(run("підсумки року камертон")).to eq("Підсумки вже йдуть 🎧")
    expect(StartYearRecapJob).not_to have_been_enqueued
  end

  describe "гатильня" do
    let(:chat) { create(:chat, telegram_id: "-1001111111111", mode: :default) }

    it "queues the chat's own recap, of a past year too" do
      expect(run("підсумки року гатильня")).to eq(Response::STOP)
      run("підсумки року гатильня 2025")

      expect(StartYearRecapJob).to have_been_enqueued.with(chat, chat, 2026, "gatylnia")
      expect(StartYearRecapJob).to have_been_enqueued.with(chat, chat, 2025, "gatylnia")
    end

    it "has no rehearsal: the test chat gets its own" do
      run("підсумки року гатильня", in_chat: test_chat)

      expect(StartYearRecapJob).to have_been_enqueued.with(test_chat, test_chat, 2026, "gatylnia")
    end

    it "needs the default mode" do
      chat.update!(mode: :accountant)

      expect(run("підсумки року гатильня")).to eq("Гатильня працює лише у звичайному режимі.")
      expect(StartYearRecapJob).not_to have_been_enqueued
    end
  end
end
