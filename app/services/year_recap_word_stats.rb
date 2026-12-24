# What the year recaps say about a word, read from YearRecapWord's data.
class YearRecapWordStats
  def initialize(data)
    @data = data.to_h
  end

  def messages = days.values.sum

  def pairs = @data["pairs"].to_a

  def authors = @data["authors"].to_a

  # [{ "user_id", "total" }, ...] of those called it, the most first.
  def called = totals("to")

  # And of those who called someone it.
  def callers = totals("from")

  # [month, messages] and [date, messages] with the most, the earlier on a tie.
  def busiest_month
    days.group_by { |day, _count| day.month }.transform_values { |rows| rows.sum(&:last) }.min_by { |month, count| [ -count, month ] }
  end

  def record_day = days.min_by { |day, count| [ -count, day ] }

  # The days of the longest break between two messages with it, as a range, or
  # nil. Only from "since" on, when it's saved: before that the bot doesn't
  # have all the messages.
  def longest_break
    since = @data["since"] && Date.iso8601(@data["since"])
    breaks = days.keys.sort.select { |day| since.nil? || day >= since }.each_cons(2).map { |day, following| (day + 1)..(following - 1) }
    breaks.select(&:any?).max_by { |range| [ range.count, -range.begin.jd ] }
  end

  private

  def days
    @days ||= @data["days"].to_h.transform_keys { |day| Date.iso8601(day) }
  end

  def totals(side)
    pairs.group_by { |pair| pair[side] }.map { |user_id, own| { "user_id" => user_id, "total" => own.sum { |pair| pair["total"] } } }
      .sort_by { |row| [ -row["total"], row["user_id"] ] }
  end
end
