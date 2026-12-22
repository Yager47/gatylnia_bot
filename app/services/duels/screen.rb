require "erb"
require "telegram/bot"

module Duels
  # A duel's one message as it stands now, with its buttons. While picks are
  # coming in it only says who has picked, not what.
  class Screen
    PICKS = { "rock" => "🪨 Камінь", "paper" => "📄 Папір", "scissors" => "✂️ Ножиці" }.freeze

    def initialize(duel, note: nil)
      @duel = duel
      @note = note
    end

    # note: a line above the rest (a draw).
    def html
      Response::Html.new(text: [ header, @note, body ].compact.join("\n\n"), markup: markup)
    end

    private

    def header
      "⚔️ <b>Дуель на #{Zhmykhcoins.count(@duel.stake)}</b>#{" · раунд #{@duel.round}" if @duel.round > 1}"
    end

    def body
      case @duel.status
      when "offered"
        "#{name(@duel.challenger)} кидає виклик: #{mention(@duel.opponent)}, камінь, ножиці чи папір?\n" \
          "Переможець забирає обидві ставки. Є година на відповідь."
      when "playing"
        "#{@duel.players.map { |player| "#{name(player)}: #{@duel.pick_of(player) ? 'вже з вибором ✅' : 'думає 🤔'}" }.join("\n")}\n\nОбирайте, суперник не побачить."
      when "finished" then result
      when "declined" then "🐔 #{name(@duel.opponent)} тікає з дуелі. #{name(@duel.challenger)} святкує без бою."
      when "expired" then "⌛ Час вийшов, дуелі не буде. Ставки лишились у власників."
      when "cancelled" then "Дуелі не буде: комусь уже не вистачає на ставку."
      end
    end

    def result
      picks = @duel.players.map { |player| "#{name(player)}: #{PICKS.fetch(@duel.pick_of(player))}" }.join("\n")
      "#{picks}\n\n🏆 Перемагає #{name(@duel.winner)}: #{Zhmykhcoins.count(@duel.stake, signed: true)}\n" \
        "💸 #{name(@duel.loser)}: #{Zhmykhcoins.count(-@duel.stake, signed: true)}"
    end

    def markup
      buttons =
        if @duel.offered?
          [ button("Прийняти", "yes"), button("Злякатись", "no") ]
        elsif @duel.playing?
          PICKS.map { |pick, label| button(label, pick) }
        end
      Telegram::Bot::Types::InlineKeyboardMarkup.new(inline_keyboard: [ buttons ]) if buttons
    end

    # The round is in the data so a late press can't count in the next one.
    def button(label, action)
      Telegram::Bot::Types::InlineKeyboardButton.new(text: label, callback_data: "duel:#{@duel.id}:#{@duel.round}:#{action}")
    end

    def name(user)
      ERB::Util.html_escape(@duel.chat.member_names.name(user))
    end

    def mention(user)
      Camerton::Formatting.mention(user, @duel.chat.member_names.name(user))
    end
  end
end
