require "rails_helper"

RSpec.describe Camerton::MemberAvatar do
  let(:size) { FakeTelegramClient::PhotoSize }

  before { allow(TelegramFileDownloader).to receive(:download) { |file_id, dir:| File.join(dir, "#{file_id}.jpg") } }

  it "downloads the largest size of the current profile photo" do
    fake_telegram.profile_photos[555] = [ [ size.new(file_id: "small", width: 160), size.new(file_id: "big", width: 640) ] ]

    expect(described_class.download("555", dir: "/tmp/x")).to eq("/tmp/x/big.jpg")
    expect(fake_telegram.calls).to include([ :get_user_profile_photos, { user_id: 555, limit: 1 } ])
  end

  it "is nil for a member with no photo, or one hidden from bots" do
    expect(described_class.download("555", dir: "/tmp/x")).to be_nil
    expect(TelegramFileDownloader).not_to have_received(:download)
  end

  it "is nil when Telegram fails" do
    fake_telegram.profile_photos[555] = [ [ size.new(file_id: "big", width: 640) ] ]
    allow(TelegramFileDownloader).to receive(:download).and_raise(TelegramFileDownloader::Error, "404")

    expect(described_class.download("555", dir: "/tmp/x")).to be_nil
  end
end
