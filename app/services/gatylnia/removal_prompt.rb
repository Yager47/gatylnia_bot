module Gatylnia
  # "Петро, видалити твоє гатіння (сьогодні о 14:20)?" with Так and Ні, from
  # the menu's 🗑 Видалити. The buttons carry the record itself, not "the
  # last one", so what's removed is what was asked about, and only its owner
  # can press them.
  class RemovalPrompt
    DATA = /\Adrop:(coffee|gato):(\d+):(yes|no)\z/

    # toast: shown to the presser alone. html: what the prompt becomes, or
    # nil to leave it.
    Result = Data.define(:toast, :html) do
      def initialize(toast: nil, html: nil)
        super
      end
    end

    def self.ours?(data)
      DATA.match?(data.to_s)
    end

    def initialize(chat:, user:)
      @chat = chat
      @user = user
      @remover = Removals::Remover.new(user: user, chat: chat)
    end

    # The question, or a String when there's nothing to remove.
    def ask(kind)
      record = kind == "coffee" ? @remover.last_coffee : @remover.last_gato
      return "#{name}: #{remove(kind, nil)}" unless record

      what = kind == "coffee" ? "твою каву" : "твоє гатіння"
      buttons = [ [ "Так", "yes" ], [ "Ні", "no" ] ].map { |label, answer| BotMenu.button(label, "drop:#{kind}:#{record.id}:#{answer}") }
      BotMenu.html("#{escape(name)}, видалити #{what} (#{time(record)})?", [ buttons ])
    end

    def press(data)
      kind, id, answer = DATA.match(data).captures
      record = (kind == "coffee" ? @chat.activities.coffee : @chat.entries).find_by(id: id)
      return Result.new(html: Response::Html.new(text: "Цього запису вже нема.")) unless record
      return Result.new(toast: "Це не твій запис") unless record.user == @user

      text = answer == "yes" ? remove(kind, record) : "Ок, лишаю."
      Result.new(html: Response::Html.new(text: escape("#{name}: #{text}")))
    end

    private

    def remove(kind, record)
      kind == "coffee" ? @remover.coffee(record) : @remover.gato(record)
    end

    def time(record)
      at = record.is_a?(Entry) ? record.created_at : record.occurred_at
      "#{at.to_date == Date.current ? 'сьогодні' : at.strftime('%d.%m')} о #{at.strftime('%H:%M')}"
    end

    def name
      @chat.member_names.name(@user)
    end

    def escape(text)
      ERB::Util.html_escape(text)
    end
  end
end
