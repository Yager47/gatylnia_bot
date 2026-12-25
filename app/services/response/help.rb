require "erb"

module Response
  # "@bot рятуй" / "@bot help": the commands that work in this chat right
  # now, for its mode and with Camerton on or off. When adding a command to
  # BotCommand, add it here too (spec/services/response/help_spec.rb checks).
  # Telegram HTML: a bullet per line, commands in bold.
  class Help
    MODE_NAMES = { "default" => "звичайний", "accountant" => "бухгалтер", "quiet" => "тихий" }.freeze
    # For the removals the AI reads (Response::Removal): any wording works.
    SIMILAR = "або щось подібне".freeze

    def initialize(chat:)
      @chat = chat
    end

    def text
      sections = [
        "Що я вмію (режим: #{MODE_NAMES.fetch(@chat.mode)}):",
        mode_section,
        camerton_section,
        notes_section,
        settings_section
      ]

      sections.compact.join("\n\n")
    end

    private

    def mode_section
      lines =
        case @chat.mode
        when "default" then default_lines
        when "accountant" then [ give_line, limit_line, *duel_lines, command("#{bot} баланс / мій баланс", "жмихкоїни всіх у чаті чи лише твої"), summary_line, *pseudonym_lines ]
        when "quiet" then [ fact("Тут я мовчу і відповідаю лише на команди.") ]
        end

      lines.join("\n")
    end

    def default_lines
      [
        command("#{bot} чи /menu", "меню з кнопками: гра, баланс, статистика, видалення"),
        command("#{bot} підтримай мене", "скажу щось підбадьорливе"),
        command("#{bot} дай ритм", "випадковий розмір такту"),
        command("#{bot} пошли мене / образь мене", "пошлю чи ображу тебе"),
        command("#{bot} пошли когось", "пошлю випадкового учасника"),
        command("#{bot} пошли @нік", "когось конкретного, за 100 жмихкоїнів, якщо вони в тебе є"),
        command("#{bot} образь когось / образь @нік", "ШІ обісре випадкового чи конкретного учасника, за #{AiOrder::ROAST_FEE} жмихкоїнів, якщо вони в тебе є"),
        command("#{bot} анекдот [про …]", "ШІ розкаже анекдот (маткор, гатіння, нерівні розміри…), за #{AiOrder::ANECDOTE_FEE} жмихкоїнів"),
        command("#{bot} камінь / ножиці / папір", "зіграємо на 10 жмихкоїнів"),
        give_line,
        limit_line,
        *duel_lines,
        command("#{bot} баланс / мій баланс", "жмихкоїни всіх у чаті чи лише твої"),
        summary_line,
        *pseudonym_lines,
        fact("За каву плачу жмихкоїнами: перша чашка +25, друга +10, третя 0, з четвертої −25; за підхід відтискань +100, до трьох на день"),
        command("#{bot} гатуни за сьогодні|тиждень|місяць", "хто скільки гатив"),
        command("#{bot} кава за … / віджимання за …", "те саме для кави й віджимань"),
        command("#{bot} видали останню каву / прибери гатіння", "приберу твій останній запис; віджимання не видаляються", hint: SIMILAR),
        command("видали каву / видали гатіння", "те саме, без мене"),
        command("#{bot} <що завгодно>", "просто поговоримо")
      ]
    end

    def give_line
      if Zhmykhcoins.new_rules?
        return command(
          "+200 / -100",
          "дати чи забрати жмихкоїни: перші #{Zhmykhcoins::Transfer::FREE_A_DAY} на день даєш безкоштовно, далі зі своїх; " \
            "забрати коштує тобі половину; число без знака не рахується",
          hint: "відповіддю на повідомлення"
        )
      end

      command("+200 / -100", "дати чи забрати жмихкоїни, до #{Reply::DAILY_BUDGET} на день; число без знака не рахується", hint: "відповіддю на повідомлення")
    end

    def limit_line
      command("#{bot} мій ліміт / ліміт", Zhmykhcoins.new_rules? ? "скільки ще можеш дати безкоштовно сьогодні" : "скільки ще можеш дати чи забрати сьогодні")
    end

    def duel_lines
      return [] unless Duels.on?(@chat)

      [ command(
        "дуель 300", "камінь-ножиці-папір на 300 жмихкоїнів з кожного; переможець забирає все",
        hint: "відповіддю на повідомлення суперника, або #{bot} дуель @нік 300"
      ) ]
    end

    def pseudonym_lines
      [
        command("#{bot} псевдонім <імʼя>", "моє імʼя для тебе в цьому чаті, до #{ChatUser::MAX_PSEUDONYM} символів, за #{Pseudonym::FEE} жмихкоїнів"),
        command("#{bot} мій псевдонім / прибери псевдонім", "показати чи безкоштовно прибрати")
      ]
    end

    def summary_line
      fact("Щопонеділка о 10:00 підсумок жмихкоїнів за тиждень")
    end

    def camerton_section
      return unless @chat.camerton_enabled?

      [
        "Камертон 🎵:",
        command("#{bot} чи /menu", "меню з кнопками команд Камертону, що не потребують відповіді на реліз"),
        command("/menu", "кнопки для цього релізу: оцінки, пропусти, оцінки артиста", hint: "відповіддю на реліз"),
        fact("Посилання з YouTube Music, Apple Music чи Spotify — запишу пісню чи альбом"),
        fact("Відповідь на нього текстом, голосовим чи кружечком — твоя оцінка 1–10"),
        *music_rewards_line,
        command("#{bot} видали мою оцінку", "приберу твою оцінку цього релізу", hint: "#{SIMILAR}, відповіддю на реліз"),
        command("#{bot} топ / дно [альбоми|пісні] [за тиждень|місяць]", "найкращі й найгірші релізи"),
        command("#{bot} оцінки", "хто як його оцінив", hint: "відповіддю на реліз"),
        command(
          "#{bot} оцінки [альбоми|пісні] <артист>",
          "усі оцінені релізи артиста з середніми, до 90; можна частину імені (coltrane)"
        ),
        command("#{bot} мої оцінки [альбоми|пісні] <артист>", "те саме, але лише твої оцінки"),
        command("#{bot} артисти", "найкращі артисти за середньою оцінкою, від 2 оцінених релізів"),
        command("#{bot} суперечливі", "релізи, де наші оцінки розійшлись найбільше"),
        command("#{bot} статистика", "скільки релізів і оцінок, середня, найактивніший місяць"),
        fact("Щодня о 09:00 нагадую, хто ще не оцінив релізи за останній тиждень"),
        command(
          "#{bot} що (шо) послухати [альбоми|пісні] [жанр або артист] [@нік]",
          "10 останніх релізів, які ти (чи хтось) ще не оцінив; жанр англійською, як на Discogs (rock, jazz, shoegaze), " \
            "чи частина імені артиста (coltrane)"
        ),
        command(
          "#{bot} що (шо) переслухати [альбоми|пісні] [жанр або артист]",
          "10 випадкових твоїх релізів з оцінкою 8–10, за жанром чи артистом, як у «що послухати»"
        ),
        command(
          "#{bot} пропусти / скіп / skip",
          "прибере реліз із твого «що послухати» й нагадувань; #{ReleaseSkip::MONTHLY_LIMIT} на місяць",
          hint: "відповіддю на реліз"
        ),
        command("#{bot} жанри", "жанри й стилі наших релізів, від найпопулярніших"),
        command("#{bot} критики", "хто скільки оцінив і наскільки суворо"),
        command("#{bot} камертони", "чиї релізи заходять найкраще"),
        command("#{bot} мій смак", "твої оцінки, улюблене й найближчий смак"),
        command("#{bot} смак з @нік", "наскільки ваші оцінки збігаються"),
        command("#{bot} вгадай / вгадай реліз", "гра: вгадай пісню чи альбом за чужим відгуком, із 6 варіантів; відповідати можеш лише ти"),
        command("#{bot} ачівки / досягнення", "усі ачівки й скільки людей їх здобули"),
        command("#{bot} мої ачівки / мої досягнення", "твої ачівки й скільки лишилось до наступних")
      ].join("\n")
    end

    def music_rewards_line
      return [] unless Zhmykhcoins::Rewards.on?(@chat)

      share, review = Zhmykhcoins::MusicRewards::SHARE, Zhmykhcoins::MusicRewards::REVIEW
      [ fact(
        "Плачу жмихкоїнами: новий для чату трек +#{share['song']}, альбом +#{share['album']} (до #{Zhmykhcoins::MusicRewards::SHARES_A_DAY} на день); " \
          "оцінка чужої пісні +#{review['song']}, альбому +#{review['album']} (до #{Zhmykhcoins::MusicRewards::REVIEWS_A_DAY} на день); ачівки теж платять"
      ) ]
    end

    def notes_section
      return unless @chat.notes_enabled?

      [
        "Замітки 📝:",
        fact("Аудіо (mp3 чи файлом wav/flac) — запишу як версію треку"),
        fact("Відповідь на нього текстом, голосовим чи кружечком — твоя замітка"),
        command("#{bot} замітки", "всі замітки до нього, по людях", hint: "відповіддю на аудіо"),
        command("#{bot} замітки @нік / мої замітки", "замітки однієї людини", hint: "відповіддю на аудіо"),
        command("#{bot} видали замітки", "прибрати свої замітки до нього", hint: "відповіддю на аудіо"),
        command("#{bot} останнє аудіо / #{bot} аудіо", "покажу, де останній трек")
      ].join("\n")
    end

    def settings_section
      [
        "Налаштування:",
        command("#{bot} режим: звичайний|бухгалтер|тихий"),
        command("#{bot} камертон: увімкни|вимкни", "оцінювання музики (зараз #{@chat.camerton_enabled? ? 'увімкнене' : 'вимкнене'})"),
        command("#{bot} замітки: увімкни|вимкни", "замітки до наших треків (зараз #{@chat.notes_enabled? ? 'увімкнені' : 'вимкнені'})"),
        command("#{bot} рятуй / help", "цей список"),
        command("/ping", "перевірити, чи я живий")
      ].join("\n")
    end

    # "• <b>@bot оцінки</b> (відповіддю на реліз) — хто як його оцінив"
    def command(text, description = nil, hint: nil)
      line = "• <b>#{escape(text)}</b>"
      line += " (#{escape(hint)})" if hint
      line += " — #{escape(description)}" if description
      line
    end

    # Something I do on my own, not a command; written as a sentence.
    def fact(text)
      "• #{escape(text)}"
    end

    def escape(text)
      ERB::Util.html_escape(text)
    end

    def bot
      BotMention.text
    end
  end
end
