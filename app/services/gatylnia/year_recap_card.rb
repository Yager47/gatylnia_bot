module Gatylnia
  # A member's гатильня year recap card (see YearRecapCardImage): how many
  # gatos, by month, and their other numbers. Гатун року's has a crown, a
  # frame and the award under the name.
  #
  # `card` is YearRecapMessages' hash: besides the shared keys, "winner",
  # "gatos", "gato_months" (12 counts), "gato_record", "gato_streak",
  # "coffee", "push_ups", "points".
  class YearRecapCard < YearRecapCardImage
    MONTHS = %w[січ лют бер кві тра чер лип сер вер жов лис гру].freeze
    AWARD = "ГАТУН РОКУ".freeze
    # The name takes one line however long. A letter is about this wide for
    # each point of its size.
    LETTER_WIDTH = 0.56
    WIDE_LETTER_WIDTH = 0.95
    WIDE_LETTER = /[[:upper:]@mwжмшщюфы]/
    NAME_WIDTH = 960

    private

    def heading = "ГАТИЛЬНЯ"

    def name(tool)
      name = @card["name"].truncate(48)
      wide = name.scan(WIDE_LETTER).size
      width = (wide * WIDE_LETTER_WIDTH) + ((name.length - wide) * LETTER_WIDTH)
      size = [ 66, (NAME_WIDTH / width).floor ].min
      text(tool, name, y: 270 + ((66 - size) / 2), size: size, color: CREAM)
    end

    def body(tool)
      award(tool) if @card["winner"]
      text(tool, @card["gatos"].to_s, y: @card["winner"] ? 475 : 440, size: 150, color: @card["winner"] ? GOLD : CREAM)
      text(tool, Plural.word(@card["gatos"], "гатіння", "гатіння", "гатінь"), y: @card["winner"] ? 672 : 637, size: 34, color: MUTED)
      text(tool, "ПО МІСЯЦЯХ", y: 745, size: 26, color: MUTED)
      bars(tool, @card["gato_months"], MONTHS, baseline: 1020, max_height: 180, width: 56, gap: 20)
      number_row(tool, numbers, y: 1090, size: 50, label_y: 1165, label_size: 25, width: 960)
      line(tool, 1255)
    end

    def numbers
      [
        [ @card["gato_record"].to_s, "рекорд за день" ],
        [ @card["gato_streak"].to_s, Plural.word(@card["gato_streak"], "день серії", "дні серії", "днів серії") ],
        [ @card["coffee"].to_s, Plural.word(@card["coffee"], "кава", "кави", "кав") ],
        [ @card["push_ups"].to_s, Plural.word(@card["push_ups"], "підхід", "підходи", "підходів") ],
        [ YearRecapMessages.number(@card["points"]), Plural.word(@card["points"], "жмихкоїн", "жмихкоїни", "жмихкоїнів") ]
      ]
    end

    def award(tool)
      tool.fill("none").stroke(GOLD).strokewidth(6).draw("rectangle 14,14 #{WIDTH - 15},#{HEIGHT - 15}").stroke("none")
      crown(tool)
      tool.fill(GOLD).draw("roundrectangle #{(WIDTH / 2) - 210},422 #{(WIDTH / 2) + 210},486 12,12")
      text(tool, AWARD, y: 426, size: 42, color: BLACK)
    end

    # Sits on the avatar, under the heading.
    def crown(tool)
      x = WIDTH / 2
      y = AVATAR_TOP + 24
      points = [ [ -44, 0 ], [ -52, -34 ], [ -24, -16 ], [ 0, -44 ], [ 24, -16 ], [ 52, -34 ], [ 44, 0 ] ]
      tool.fill(GOLD).stroke(BLACK).strokewidth(2)
      tool.draw("polygon #{points.map { |dx, dy| "#{x + dx},#{y + dy}" }.join(' ')}").stroke("none")
    end
  end
end
