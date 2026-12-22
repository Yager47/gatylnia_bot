require "rails_helper"

RSpec.describe Zhmykhcoins::MusicRewards do
  let(:chat) { create(:chat, mode: :accountant, camerton_enabled: true) }
  let!(:petro) { create(:user, chats: [ chat ]) }
  let!(:olga) { create(:user, chats: [ chat ]) }
  let(:noon) { Time.zone.local(2027, 1, 5, 12) }

  before { travel_to noon }

  def share(user, kind: :song, at: noon, release: create(:release, :resolved, kind: kind), announced_at: at)
    create(:release_share, chat: chat, user: user, release: release, shared_at: at, announced_at: announced_at)
  end

  def review(user, to, at: noon, score: 7)
    create(:review, chat: chat, user: user, release: to.release, score: score).tap do |review|
      create(:review_message, review: review, release_share: to, sent_at: at)
    end
  end

  def sync
    described_class.new(chat).sync
  end

  def earned(user)
    Point.where(user: user).where.not(reward_key: nil).order(:id).pluck(:amount)
  end

  def balance(user)
    Zhmykhcoins.balance(user, chat)
  end

  it "pays 10 for a track and 20 for an album, once" do
    share(petro)
    share(petro, kind: :album, at: noon + 1.minute)

    2.times { sync }

    expect(earned(petro)).to eq([ 10, 20 ])
    expect(balance(petro)).to eq(1030)
  end

  it "pays nothing for a release shared here before, or not announced yet" do
    old = share(olga, at: 1.year.ago)
    share(petro, release: old.release)
    share(petro, announced_at: nil)
    sync

    expect(earned(petro) + earned(olga)).to be_empty
  end

  it "pays for the first 5 shares and 3 reviews of a Kyiv day" do
    shares = Array.new(6) { |n| share(petro, at: noon + n.minutes) }
    shares.each { |shared| review(olga, shared) }
    share(petro, at: Time.zone.local(2027, 1, 6))
    sync

    expect(earned(petro)).to eq([ 10 ] * 6)
    expect(earned(olga)).to eq([ 20 ] * 3)
  end

  it "pays 20 for scoring someone's song and 50 for an album, not for your own or without a score" do
    song, album = share(petro), share(petro, kind: :album)
    [ song, album ].each { |shared| review(olga, shared) }
    review(petro, song)
    review(create(:user, chats: [ chat ]), song, score: nil)
    sync

    expect(earned(olga)).to eq([ 20, 50 ])
    expect(Point.where("reward_key LIKE 'review-%'").pluck(:user_id).uniq).to eq([ olga.id ])
  end

  it "leaves out reviews from before the new year" do
    review(olga, share(petro, at: Time.zone.local(2026, 12, 31, 20)), at: Time.zone.local(2026, 12, 31, 23, 59))
    sync

    expect(Point.where.not(reward_key: nil)).to be_empty
  end

  it "takes a removed review's reward back" do
    removed = review(olga, share(petro, kind: :album))
    sync
    removed.destroy!
    sync

    expect(balance(olga)).to eq(1000)
  end

  it "can't be farmed by spending the reward, removing the review and writing it again" do
    shared = share(petro, kind: :album)
    removed = review(olga, shared)
    sync
    Zhmykhcoins.spend(olga, chat, 1030, reason: "x")
    removed.destroy!
    sync
    expect(balance(olga)).to eq(0)

    review(olga, shared)
    sync
    expect(balance(olga)).to eq(20)
  end

  it "pays once when two releases turn out to be the same" do
    first, second = share(petro, kind: :album), share(petro, kind: :album, at: noon + 1.minute)
    sync
    second.update!(release: first.release)
    sync

    expect(earned(petro)).to eq([ 20 ])
  end

  it "does nothing in a chat without жмихкоїни, without Camerton, or before the new year" do
    share(petro)
    chat.update!(mode: :quiet)
    sync
    chat.update!(mode: :default, camerton_enabled: false)
    sync
    chat.update!(camerton_enabled: true)
    travel_to Time.zone.local(2026, 12, 31, 23, 59)
    sync

    expect(Point.count).to eq(0)
  end

  it "is explained in the help" do
    expect(Response::Help.new(chat: chat).text).to include("новий для чату трек +10, альбом +20 (до 5 на день); оцінка чужої пісні +20, альбому +50 (до 3 на день)")
  end
end
