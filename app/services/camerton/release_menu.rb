require "telegram/bot"

module Camerton
  # "/menu" (or a bare "@bot") in reply to a shared release or its
  # announcement, in a chat with Camerton on: a menu about that release
  # instead of the main one (Menu). Telegram can't show buttons only while
  # someone is replying, so the reply opens them instead.
  #
  # Each button carries the share's id and runs for whoever pressed, posting
  # the answer as a new message: Оцінки (the release card), Оцінки артиста
  # and Мої оцінки артиста ("[мої] оцінки <artist>", left out while the
  # release has no artist), and Пропусти (ReleaseSkipper, for the presser).
  module ReleaseMenu
    CALLBACK_DATA = /\Arel:(\d+):(\w+)\z/

    # Action => button label, in rows of two.
    BUTTONS = {
      "card" => "📊 Оцінки",
      "skip" => "⏭ Пропусти",
      "artist" => "🎤 Оцінки артиста",
      "my_artist" => "🙋 Мої оцінки артиста"
    }.freeze
    ARTIST_ACTIONS = %w[artist my_artist].freeze

    Press = Data.define(:share_id, :action)

    module_function

    # A Response::Html: the release, linked to its share, and the buttons.
    def message(share)
      actions = BUTTONS.keys
      actions -= ARTIST_ACTIONS if share.release.artist.blank?
      rows = actions.map { |action| button(share, action) }.each_slice(2).to_a

      Response::Html.new(
        text: "#{Formatting.release_link(share, share.chat)} — що показати?",
        markup: Telegram::Bot::Types::InlineKeyboardMarkup.new(inline_keyboard: rows)
      )
    end

    # What a pressed button's callback data asks for, or nil when it isn't a
    # release menu button.
    def press(data)
      match = CALLBACK_DATA.match(data.to_s)
      Press.new(share_id: match[1].to_i, action: match[2]) if match && BUTTONS.key?(match[2])
    end

    # The answer to `action` on `share` for `user` (a Response outcome).
    def answer(share:, action:, user:)
      chat = share.chat
      case action
      when "card" then ReleaseCard.new(share).text
      when "skip" then ReleaseSkipper.new(chat: chat, user: user, share: share).call
      when *ARTIST_ACTIONS
        artist = share.release.artist
        return "У #{Formatting.release(share.release)} нема артиста." if artist.blank?

        ArtistScores.new(chat: chat, artist: artist, user: (user if action == "my_artist")).response
      end
    end

    def button(share, action)
      Telegram::Bot::Types::InlineKeyboardButton.new(text: BUTTONS.fetch(action), callback_data: "rel:#{share.id}:#{action}")
    end
  end
end
