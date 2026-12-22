module Gatylnia
  # "Петро, анекдот за 50 жмихкоїнів. Точно?" with Так and Ні, from the
  # menu's paid buttons, so a stray tap costs nothing. Only who asked can
  # answer, and only once: Так runs the typed command (Response::AiOrder),
  # which takes the fee.
  class OrderPrompt
    DATA = /\Abuy:(roast|anecdote):(\d+):(yes|no)\z/
    # How an unanswered prompt ends; an answered one no longer does.
    QUESTION = "Точно?".freeze

    Order = Data.define(:label, :what, :command, :fee)
    ORDERS = {
      "roast" => Order.new(label: "😈 Образь когось", what: "образа для когось випадкового",
        command: Response::AiOrder::ROAST_RANDOM, fee: Response::AiOrder::ROAST_FEE),
      "anecdote" => Order.new(label: "😂 Анекдот", what: "анекдот",
        command: Response::AiOrder::ANECDOTE, fee: Response::AiOrder::ANECDOTE_FEE)
    }.freeze

    # toast: shown to the presser alone. html: what the prompt becomes, or
    # nil to leave it. command: what to run after that, if anything.
    Result = Data.define(:toast, :html, :command) do
      def initialize(toast: nil, html: nil, command: nil)
        super
      end
    end

    def self.ours?(data)
      DATA.match?(data.to_s)
    end

    # user: who pressed, nil when the bot doesn't know them.
    def initialize(chat:, user:)
      @chat = chat
      @user = user
    end

    # The question, or a String when the balance doesn't cover it.
    def ask(kind)
      order = ORDERS.fetch(kind)
      return "#{name}: #{Zhmykhcoins.not_enough(@user, @chat, order.fee)}" if too_poor?(kind, order.fee)

      buttons = [ [ "Так", "yes" ], [ "Ні", "no" ] ].map { |label, answer| BotMenu.button(label, "buy:#{kind}:#{@user.id}:#{answer}") }
      BotMenu.html("#{escape(name)}, #{order.what} за #{Zhmykhcoins.count(order.fee)}. #{QUESTION}", [ buttons ])
    end

    # Call it in the transaction that edits the prompt: the lock on its
    # history row makes a second press wait, then find it answered.
    def press(data, message_id:)
      kind, user_id, answer = DATA.match(data).captures
      return Result.new(toast: "Це не твоє замовлення") unless @user&.id == user_id.to_i

      prompt = @chat.messages.assistant.lock.find_by(telegram_message_id: message_id)
      return Result.new(toast: "Ця кнопка вже не діє") unless @chat.default? && prompt&.content&.end_with?(QUESTION)
      return Result.new(html: closed("Ок, не треба.")) if answer == "no"

      order = ORDERS.fetch(kind)
      Result.new(toast: "Пишу…", html: closed(order.label), command: order.command)
    end

    private

    # As in Response::AiOrder: until the new rules an anecdote may take the
    # balance below zero.
    def too_poor?(kind, fee)
      (kind == "roast" || Zhmykhcoins.new_rules?) && !Zhmykhcoins.affordable?(@user, @chat, fee)
    end

    def closed(text)
      Response::Html.new(text: escape("#{name}: #{text}"))
    end

    def name
      @chat.member_names.name(@user)
    end

    def escape(text)
      ERB::Util.html_escape(text)
    end
  end
end
