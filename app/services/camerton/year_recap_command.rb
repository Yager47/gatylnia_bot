module Camerton
  # "@bot підсумки року [рік]": posts the Camerton recap of the year (this
  # one by default) as a run of messages (StartYearRecapJob). Not in the
  # help: it's a surprise, run by one member, YEAR_RECAP_OWNER_ID (a Telegram
  # user id); for anyone else, or with it unset, the command doesn't exist.
  #
  # Rehearsal: in the chat YEAR_RECAP_TEST_CHAT_ID, the recap is built from
  # the chat YEAR_RECAP_SOURCE_CHAT_ID (Telegram chat ids) and isn't stored.
  # Everywhere else it's the chat's own, needs Camerton on, and is stored
  # (YearRecap).
  class YearRecapCommand
    PATTERN = /\Aпідсумки року(?: (\d{4}))?\z/

    def initialize(command:, chat:, user:, now: Time.current)
      @command = command.strip
      @chat = chat
      @user = user
      @now = now
    end

    # Response::STOP once the run is queued, a reply when it can't start, or
    # nil when the command isn't this (or isn't the owner's).
    def call
      match = PATTERN.match(@command)
      return unless match && owner?

      year = match[1]&.to_i || @now.year
      return "#{year} ще не настав." if year > @now.year

      source = source_chat
      return "Камертон тут не увімкнений." unless source&.camerton_enabled?
      return "Підсумки вже йдуть 🎧" if YearRecapDelivery.sending_in?(@chat, now: @now)

      StartYearRecapJob.perform_later(@chat, source, year)
      Response::STOP
    end

    private

    def owner?
      @user.telegram_id.to_s == ENV["YEAR_RECAP_OWNER_ID"]
    end

    def source_chat
      return @chat unless @chat.telegram_id.to_s == ENV["YEAR_RECAP_TEST_CHAT_ID"]

      Chat.find_by(telegram_id: ENV["YEAR_RECAP_SOURCE_CHAT_ID"].to_s)
    end
  end
end
