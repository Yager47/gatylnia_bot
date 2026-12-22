# "@bot підсумки року камертон [рік]" and "@bot підсумки року гатильня [рік]":
# post that recap of the year (this one by default) as a run of messages
# (StartYearRecapJob). Not in the help: it's a surprise, run by one member,
# YEAR_RECAP_OWNER_ID (a Telegram user id); for anyone else, or with it
# unset, the command doesn't exist.
#
# Камертон needs Camerton on in the chat, гатильня the default mode.
#
# Rehearsal, Камертон only: in the chat YEAR_RECAP_TEST_CHAT_ID, the recap is
# built from the chat YEAR_RECAP_SOURCE_CHAT_ID (Telegram chat ids) and
# isn't stored (YearRecap).
class YearRecapCommand
  KINDS = { "камертон" => "camerton", "гатильня" => "gatylnia" }.freeze
  PATTERN = /\Aпідсумки року (#{KINDS.keys.join('|')})(?: (\d{4}))?\z/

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

    kind = KINDS.fetch(match[1])
    year = match[2]&.to_i || @now.year
    return "#{year} ще не настав." if year > @now.year

    source = kind == "camerton" ? camerton_source : @chat
    return refusal(kind) unless available?(kind, source)
    return "Підсумки вже йдуть 🎧" if YearRecapDelivery.sending_in?(@chat, now: @now)

    StartYearRecapJob.perform_later(@chat, source, year, kind)
    Response::STOP
  end

  private

  def owner?
    @user.telegram_id.to_s == ENV["YEAR_RECAP_OWNER_ID"]
  end

  def camerton_source
    return @chat unless @chat.telegram_id.to_s == ENV["YEAR_RECAP_TEST_CHAT_ID"]

    Chat.find_by(telegram_id: ENV["YEAR_RECAP_SOURCE_CHAT_ID"].to_s)
  end

  def available?(kind, source)
    kind == "camerton" ? source&.camerton_enabled? : source.default?
  end

  def refusal(kind)
    kind == "camerton" ? "Камертон тут не увімкнений." : "Гатильня працює лише у звичайному режимі."
  end
end
