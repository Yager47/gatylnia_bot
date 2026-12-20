require "rails_helper"

RSpec.describe Camerton::ListPages do
  let(:chat) { create(:chat, telegram_id: "-1001234567890", camerton_enabled: true) }
  let(:olya) { create(:user, first_name: "Olya", last_name: nil, chats: [ chat ]) }

  def share(count)
    count.times do |index|
      release = create(:release, :resolved, artist: "Artist", title: "R#{index}")
      create(:release_share, chat: chat, release: release, shared_at: index.days.ago)
    end
  end

  def to_listen
    PagedList.new(chat: chat, user: olya, requested_by: olya, list: "to_listen")
  end

  def buttons(reply)
    reply.markup.inline_keyboard.first.map { |button| [ button.text, button.callback_data ] }
  end

  describe ".start" do
    it "saves a list longer than a page and gives it a Ще button" do
      share(12)

      reply = described_class.start(to_listen)

      paged_list = PagedList.sole
      expect(reply).to be_a(Response::Html)
      expect(reply.text).to include("сторінка 1 з 2")
      expect(buttons(reply)).to eq([ [ "Ще »", "pl:#{paged_list.id}:1" ] ])
      expect(paged_list).to have_attributes(chat: chat, user: olya, requested_by: olya, list: "to_listen")
    end

    it "saves nothing and adds no buttons for a list of one page" do
      share(10)

      reply = described_class.start(to_listen)

      expect(reply.markup).to be_nil
      expect(PagedList.count).to eq(0)
    end
  end

  describe ".turn" do
    let!(:paged_list) { create(:paged_list, chat: chat, user: olya) }

    before { share(23) }

    it "renders the page asked for with « Назад and Ще on a middle page" do
      reply = described_class.turn(chat: chat, user: olya, data: "pl:#{paged_list.id}:1")

      expect(reply.text).to include("🎵 Artist — R10").and include("сторінка 2 з 3")
      expect(buttons(reply)).to eq([ [ "« Назад", "pl:#{paged_list.id}:0" ], [ "Ще »", "pl:#{paged_list.id}:2" ] ])
    end

    it "has only « Назад on the last page" do
      reply = described_class.turn(chat: chat, user: olya, data: "pl:#{paged_list.id}:2")

      expect(buttons(reply)).to eq([ [ "« Назад", "pl:#{paged_list.id}:1" ] ])
    end

    it "drops the buttons once the list fits on one page" do
      Release.where.not(title: %w[R0 R1]).find_each { |release| create(:review, chat: chat, user: olya, release: release, score: 5) }

      reply = described_class.turn(chat: chat, user: olya, data: "pl:#{paged_list.id}:2")

      expect(reply.text).to include("R0").and include("R1")
      expect(reply.markup).to be_nil
    end

    it "pages «що переслухати» through the shuffle of its seed" do
      23.times { |n| create(:review, chat: chat, user: olya, release: create(:release, :album, :resolved, title: "A#{n}"), score: 9) }
      relisten = create(:paged_list, chat: chat, user: olya, list: "relisten", seed: 42)

      first = described_class.turn(chat: chat, user: olya, data: "pl:#{relisten.id}:1")
      again = described_class.turn(chat: chat, user: olya, data: "pl:#{relisten.id}:1")

      expect(first.text).to start_with("🔁 Що переслухати").and include("сторінка 2 з 3")
      expect(again.text).to eq(first.text)
    end

    it "turns pages only for who asked, not the member whose list it is" do
      asker = create(:user, chats: [ chat ])
      asked_for_olya = create(:paged_list, chat: chat, user: olya, requested_by: asker)

      expect(described_class.turn(chat: chat, user: asker, data: "pl:#{asked_for_olya.id}:1").text).to include("сторінка 2 з 3")
      expect(described_class.turn(chat: chat, user: olya, data: "pl:#{asked_for_olya.id}:1")).to be_nil
      expect(described_class.turn(chat: chat, user: nil, data: "pl:#{asked_for_olya.id}:1")).to be_nil
    end

    it "ignores data that isn't ours or names a list of another chat" do
      other = create(:paged_list)

      expect(described_class.turn(chat: chat, user: olya, data: "something")).to be_nil
      expect(described_class.turn(chat: chat, user: olya, data: "pl:#{other.id}:1")).to be_nil
      expect(described_class.turn(chat: chat, user: olya, data: nil)).to be_nil
    end
  end
end
