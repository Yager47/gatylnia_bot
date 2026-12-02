require "rails_helper"

RSpec.describe Camerton::ReleaseOwners do
  let(:chat) { create(:chat, camerton_enabled: true) }
  let(:olya) { create(:user, chats: [ chat ]) }
  let(:petro) { create(:user, chats: [ chat ]) }
  let(:release) { create(:release, :resolved) }

  def share(by:, at:, in_chat: chat)
    create(:release_share, chat: in_chat, release: release, user: by, shared_at: at)
  end

  def import(by:, at:, in_chat: chat, score: 7)
    create(:review, chat: in_chat, release: release, user: by, score: score, scored_at: at, source: :spreadsheet)
  end

  def owner
    described_class.user_id(chat, release)
  end

  it "gives each release to its first sharer, not to later re-sharers" do
    share(by: olya, at: 3.days.ago)
    share(by: petro, at: 1.day.ago)
    share(by: olya, at: 2.hours.ago)

    expect(owner).to eq(olya.id)
  end

  it "breaks a tie on the share time by id" do
    share(by: petro, at: 1.day.ago)
    share(by: olya, at: 1.day.ago)

    expect(owner).to eq(petro.id)
  end

  it "gives a release imported before its first share to the importer" do
    import(by: petro, at: 2.days.ago)
    share(by: olya, at: 1.day.ago)

    expect(owner).to eq(petro.id)
  end

  it "gives a release only imported to its earliest importer" do
    import(by: olya, at: 1.day.ago)
    import(by: petro, at: 2.days.ago)

    expect(owner).to eq(petro.id)
  end

  it "keeps the first sharer when the import came later, at the same time, or in another chat" do
    share(by: olya, at: 2.days.ago)
    import(by: petro, at: 2.days.ago)
    import(by: create(:user, chats: [ chat ]), at: 1.day.ago)
    import(by: create(:user), at: 3.days.ago, in_chat: create(:chat))

    expect(owner).to eq(olya.id)
  end

  it "ignores live reviews and imported rows without a score" do
    create(:review, chat: chat, release: release, user: petro, score: 8, scored_at: 3.days.ago, source: :telegram)
    import(by: create(:user, chats: [ chat ]), at: 3.days.ago, score: nil)
    share(by: olya, at: 1.day.ago)

    expect(owner).to eq(olya.id)
  end

  it "has no owner for a release nobody brought to the chat" do
    share(by: olya, at: 1.day.ago, in_chat: create(:chat))

    expect(owner).to be_nil
  end

  it "lists the owned releases of a member and the owners of given releases" do
    share(by: olya, at: 2.days.ago)
    other = create(:release, :resolved)
    create(:release_share, chat: chat, release: other, user: petro, shared_at: 1.day.ago)

    expect(Release.where(id: described_class.release_ids(chat, olya))).to eq([ release ])
    expect(described_class.pairs(chat, [ release.id, other.id ])).to eq(Set[[ release.id, olya.id ], [ other.id, petro.id ]])
  end
end
