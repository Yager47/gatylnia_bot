require "erb"

module Zhmykhcoins
  # The last message of the 2026 гатильня recap: what changes with
  # NEW_RULES_FROM. Telegram HTML; the numbers come from the rules
  # themselves. Can be deleted once the new rules have started.
  class Announcement
    # Whether a recap of year posted now should end with it.
    def self.due?(year)
      year == NEW_RULES_FROM.year - 1 && !Zhmykhcoins.new_rules?
    end

    # Whether a recap has ended with it in any of the chats.
    def self.sent_to?(chats)
      YearRecapDelivery.where(chat: chats).where("sent_count >= jsonb_array_length(parts)")
        .where("parts @> ?", [ { announcement: true } ].to_json).exists?
    end

    # winners: the names of Гатун року, or of everyone tied for it.
    def initialize(chat:, winners:)
      @chats = Bank.sharing_with(chat)
      @winners = winners
    end

    # The recap's message, marked for sent_to?.
    def part
      { "text" => text, "announcement" => true }
    end

    def text
      [
        "💰 <b>І ще одне: з 1 січня жмихкоїни працюють по-новому</b>",
        "Усе, що ви назбирали, іде в архів. Опівночі кожен починає з <b>#{Bank::OPENING}</b>#{winners_clause}.",
        bank,
        "🎁 <b>Дарувати.</b> Перші #{Transfer::FREE_A_DAY} на день безкоштовно, далі зі своєї кишені. Денного ліміту більше нема.",
        "😈 <b>Забирати.</b> Коштує тобі половину: забираєш 100, платиш 50.",
        "🕳 <b>Нижче нуля не буває.</b> Нема жмихкоїнів — нема анекдотів і камінь-ножиці-папір.",
        "⚔️ <b>Дуелі, вже зараз.</b> Напиши «дуель 300» відповіддю на чиєсь повідомлення. Камінь-ножиці-папір, переможець забирає обидві ставки.",
        *music,
        "Решта чекає півночі, а поки все по-старому. Витрачайте, поки є 😏"
      ].compact.join("\n\n")
    end

    private

    def winners_clause
      return if @winners.empty?

      ", а #{@winners.one? ? 'Гатун' : 'Гатуни'} року, #{escape(@winners.join(', '))}, з <b>#{Bank::WINNER_OPENING}</b>"
    end

    def bank
      "🏦 <b>Один банк.</b> #{names(@chats)} тепер мають спільний баланс." if @chats.many?
    end

    # Only for the chats where Camerton is on as well.
    def music
      chats = @chats.select { |chat| chat.camerton_enabled? && !chat.quiet? }
      return [] if chats.empty?

      share, review, payout = MusicRewards::SHARE, MusicRewards::REVIEW, Achievements::Payout::AMOUNTS
      [
        "🎵 <b>Музика в #{names(chats)}.</b> Новий трек +#{share['song']}, альбом +#{share['album']} (до #{MusicRewards::SHARES_A_DAY} на день). " \
          "Оцінка чужої пісні +#{review['song']}, альбому +#{review['album']} (до #{MusicRewards::REVIEWS_A_DAY} на день).",
        "🏅 <b>Ачівки теж платять:</b> до #{payout.values.max} за одну. А найзневаженіший камертон тижня втрачає #{payout.fetch('worst_sharer').abs}."
      ]
    end

    def names(chats)
      escape(chats.map { |chat| "«#{chat.title}»" }.join(" і "))
    end

    def escape(text)
      ERB::Util.html_escape(text)
    end
  end
end
