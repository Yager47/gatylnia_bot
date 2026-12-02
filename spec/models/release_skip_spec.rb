require "rails_helper"

RSpec.describe ReleaseSkip do
  it "allows one skip per member, release and chat" do
    skip = create(:release_skip)

    duplicate = build(:release_skip, chat: skip.chat, user: skip.user, release: skip.release)
    expect(duplicate).not_to be_valid
    expect(build(:release_skip, chat: create(:chat), user: skip.user, release: skip.release)).to be_valid
  end

  it "counts skips by the Kyiv calendar month" do
    now = Time.zone.parse("2026-12-01 00:30") # 22:30 UTC on Nov 30
    late_november = create(:release_skip, created_at: Time.zone.parse("2026-11-30 23:59"))
    december = create(:release_skip, created_at: Time.zone.parse("2026-12-01 00:00"))

    expect(described_class.in_month_of(now)).to contain_exactly(december)
    expect(described_class.in_month_of(now - 1.hour)).to contain_exactly(late_november)
  end
end
