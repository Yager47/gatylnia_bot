require "telegram/bot"

module Camerton
  # "/menu" (or a bare "@bot") in reply to a shared release or its
  # announcement, in a chat with Camerton on: a menu about that release
  # instead of the main one (Menu). Telegram can't show buttons only while
  # someone is replying, so the reply opens them instead.
  #
  # Each button carries the share's id and runs for whoever pressed, posting
  # the answer as a new message: Оцінки (the release card) and Пропусти
  # (ReleaseSkipper, for the presser). 🎤 Артист (left out while the release
  # has no artist) turns the menu into the artist's screen: Усе, Пісні,
  # Альбоми, and the same for the presser's own scores ("[мої] оцінки
  # [альбоми|пісні] <artist>"); a pick turns the menu back, like Menu's
  # sub-menus.
  module ReleaseMenu
    MAIN = "main".freeze
    ARTIST = "artist".freeze
    CALLBACK_DATA = /\Arel:(\d+):(\w+)\z/

    # Main screen action => button label.
    ACTIONS = {
      "card" => "📊 Оцінки",
      "skip" => "⏭ Пропусти"
    }.freeze

    # Artist screen action => [button label, kind ("song"/"album", nil for
    # both), only the presser's scores].
    ARTIST_ACTIONS = {
      "a_all" => [ "Усе", nil, false ],
      "a_song" => [ "🎵 Пісні", "song", false ],
      "a_album" => [ "💿 Альбоми", "album", false ],
      "m_all" => [ "🙋 Мої: усе", nil, true ],
      "m_song" => [ "🙋 Мої пісні", "song", true ],
      "m_album" => [ "🙋 Мої альбоми", "album", true ]
    }.freeze

    # What a press does: answer `action`, if any, then show `screen` on the
    # menu message, if any.
    Press = Data.define(:share_id, :action, :screen)

    module_function

    def message(share)
      screen(share, MAIN)
    end

    # The main screen or the artist's (the main one while the release has
    # no artist), as a Response::Html.
    def screen(share, name)
      link = Formatting.release_link(share, share.chat)
      artist = share.release.artist
      return main(share, link) if name == MAIN || artist.blank?

      rows = [
        [ button(share, "a_all") ],
        [ button(share, "a_song"), button(share, "a_album") ],
        [ button(share, "m_all") ],
        [ button(share, "m_song"), button(share, "m_album") ],
        [ button(share, MAIN, "« Назад") ]
      ]
      html("#{link}\n🎤 #{ERB::Util.html_escape(artist)} — чиї оцінки?", rows)
    end

    # What a pressed button's callback data asks for, or nil when it isn't a
    # release menu button.
    def press(data)
      match = CALLBACK_DATA.match(data.to_s)
      return unless match

      share_id, key = match[1].to_i, match[2]
      if ACTIONS.key?(key)
        Press.new(share_id: share_id, action: key, screen: nil)
      elsif ARTIST_ACTIONS.key?(key)
        Press.new(share_id: share_id, action: key, screen: MAIN)
      elsif [ MAIN, ARTIST ].include?(key)
        Press.new(share_id: share_id, action: nil, screen: key)
      end
    end

    # The answer to `action` on `share` for `user` (a Response outcome).
    def answer(share:, action:, user:)
      chat = share.chat
      case action
      when "card" then ReleaseCard.new(share).text
      when "skip" then ReleaseSkipper.new(chat: chat, user: user, share: share).call
      when *ARTIST_ACTIONS.keys
        artist = share.release.artist
        return "У #{Formatting.release(share.release)} нема артиста." if artist.blank?

        _, kind, mine = ARTIST_ACTIONS.fetch(action)
        ArtistScores.new(chat: chat, artist: artist, kind: kind, user: (user if mine)).response
      end
    end

    def main(share, link)
      rows = [ ACTIONS.keys.map { |action| button(share, action) } ]
      rows << [ button(share, ARTIST, "🎤 Артист") ] if share.release.artist.present?
      html("#{link} — що показати?", rows)
    end

    def button(share, key, label = ACTIONS[key] || ARTIST_ACTIONS.fetch(key).first)
      Telegram::Bot::Types::InlineKeyboardButton.new(text: label, callback_data: "rel:#{share.id}:#{key}")
    end

    def html(text, rows)
      Response::Html.new(text: text, markup: Telegram::Bot::Types::InlineKeyboardMarkup.new(inline_keyboard: rows))
    end
  end
end
