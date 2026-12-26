module Gatylnia
  # The default mode's menu (BotMenu): buttons for its commands that take no
  # arguments. A press runs the command through Response::BotCommand for
  # whoever pressed, posts the answer as a new message and deletes the menu;
  # Статистика, Камінь-ножиці-папір and Видалити turn the menu into a
  # sub-menu first.
  # Accountant mode has only the "coins" screen.
  module Menu
    # What a press does: run `command` (after "@bot"), or ask to confirm the
    # removal of `remove` or the paid `order`, and close the menu, unless it
    # `stays`; or show `screen` on the menu message. personal: the command's
    # answer doesn't say who it's about.
    Press = Data.define(:command, :remove, :order, :screen, :personal, :stays) do
      def initialize(command: nil, remove: nil, order: nil, screen: nil, personal: false, stays: false)
        super
      end
    end

    DATA = /\Agm:(\w+)(?::(\w+))?\z/

    # Key => [button label, command after "@bot"].
    COMMANDS = {
      "balance" => [ "💰 Мій баланс", "мій баланс" ],
      "limit" => [ "🎟 Мій ліміт", "мій ліміт" ],
      "fu" => [ "🖕 Пошли когось", "пошли когось" ],
      "support" => [ "🤗 Підтримай мене", "підтримай мене" ],
      "rhythm" => [ "🥁 Дай ритм", "дай ритм" ],
      "help" => [ "🆘 Рятуй", "рятуй" ]
    }.freeze
    COINS = %w[balance limit].freeze
    WEAPONS = { "rock" => [ "🪨 Камінь", "камінь" ], "paper" => [ "📄 Папір", "папір" ], "scissors" => [ "✂️ Ножиці", "ножиці" ] }.freeze
    STATS = { "gato" => [ "💩 Гатуни", "гатуни" ], "coffee" => [ "☕ Кава", "кава" ], "pushups" => [ "💪 Віджимання", "віджимання" ] }.freeze
    PERIODS = { "day" => [ "Сьогодні", "сьогодні" ], "week" => [ "Тиждень", "тиждень" ], "month" => [ "Місяць", "місяць" ] }.freeze
    REMOVALS = { "coffee" => "☕ Останню каву", "gato" => "💩 Останнє гатіння" }.freeze

    module_function

    def ours?(data)
      DATA.match?(data.to_s)
    end

    # Nil when it isn't one of the chat's buttons: forged, or left from
    # before the chat's mode changed.
    def press(data, chat:)
      key, option = DATA.match(data.to_s)&.captures
      return unless chat.default? || (chat.accountant? && [ "coins", "start", *COINS ].include?(key))

      if option.nil?
        return Press.new(command: COMMANDS[key].last, personal: COINS.include?(key)) if COMMANDS.key?(key)
        return Press.new(order: key) if OrderPrompt::ORDERS.key?(key)

        Press.new(screen: key) if [ "start", "main", "coins", "rps", "stats", "remove", *STATS.keys ].include?(key)
      elsif key == "rps" && WEAPONS.key?(option)
        # The menu stays on the weapons for another go.
        Press.new(command: WEAPONS[option].last, personal: true, stays: true)
      elsif STATS.key?(key) && PERIODS.key?(option)
        Press.new(command: "#{STATS[key].last} за #{PERIODS[option].last}")
      elsif key == "remove" && REMOVALS.key?(option)
        Press.new(remove: option)
      end
    end

    def screen(name, chat:)
      case name
      when "start" then BotMenu.start(chat)
      when "main" then BotMenu.html("🚽 Гатильня — що робимо?", main_rows(chat))
      when "coins" then BotMenu.html("💰 Жмихкоїни", [ commands(*COINS), *([ BotMenu.back("menu:main") ] if chat.camerton_enabled?) ])
      when "rps" then BotMenu.html("✂️ Камінь-ножиці-папір на #{Zhmykhcoins.count(Response::RpsGame::STAKE)}", [ options("rps", WEAPONS), back ])
      when "stats" then BotMenu.html("📊 Статистика — чого?", [ STATS.map { |key, (label, _)| button(label, key) }, back ])
      when *STATS.keys then BotMenu.html("#{STATS.fetch(name).first} — за який час?", [ options(name, PERIODS), BotMenu.back("gm:stats") ])
      when "remove" then BotMenu.html("🗑 Що видалити? Лише твоє й лише останнє.", [ REMOVALS.map { |key, label| button(label, "remove:#{key}") }, back ])
      end
    end

    def main_rows(chat)
      [
        [ button("✂️ Камінь-ножиці-папір", "rps") ],
        commands(*COINS),
        [ button("📊 Статистика", "stats"), button("🗑 Видалити", "remove") ],
        commands("fu", "support"),
        OrderPrompt::ORDERS.map { |key, order| button("#{order.label} (#{order.fee})", key) },
        commands("rhythm", "help"),
        *([ BotMenu.back(BotMenu::START_DATA) ] if BotMenu.choice?(chat))
      ]
    end

    def commands(*keys)
      keys.map { |key| button(COMMANDS.fetch(key).first, key) }
    end

    def options(name, choices)
      choices.map { |key, (label, _)| button(label, "#{name}:#{key}") }
    end

    def back
      BotMenu.back("gm:main")
    end

    def button(label, data)
      BotMenu.button(label, "gm:#{data}")
    end
  end
end
