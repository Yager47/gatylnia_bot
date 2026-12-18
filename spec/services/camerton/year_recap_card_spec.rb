require "rails_helper"

# Draws real PNGs: needs ImageMagick (6 on CI and Heroku, 7 works too).
RSpec.describe Camerton::YearRecapCard do
  let(:card) do
    {
      "name" => "@olya", "year" => 2026, "title" => "Джазова інквізиторка", "scores" => 253, "average" => 7.42,
      "streak_days" => 12, "achievements" => 92, "score_counts" => [ 9, 6, 8, 10, 14, 22, 41, 58, 47, 38 ],
      "artist" => "John Coltrane", "styles" => [ "Alternative Rock", "Post-Punk" ]
    }
  end
  let(:path) { Rails.root.join("tmp/year-recap-card-spec-#{SecureRandom.hex(4)}.png").to_s }

  after { FileUtils.rm_f(path) }

  def draw(overrides = {})
    described_class.new(card.merge(overrides)).write(path)
    MiniMagick::Image.open(path)
  end

  it "draws a 1080×1350 PNG" do
    image = draw

    expect(image.type).to eq("PNG")
    expect(image.dimensions).to eq([ 1080, 1350 ])
  end

  # The colour at x, y as [red, green, blue], 0 to 255.
  def colour_at(x, y)
    tool = MiniMagick::Tool.new(MiniMagick.imagemagick7? ? "magick" : "convert")
    tool << path
    tool.crop("1x1+#{x}+#{y}").depth(8)
    tool << "txt:-"
    tool.call[/#(\h{6})/, 1].scan(/../).map { |hex| hex.to_i(16) }
  end

  it "draws the avatar round under the header, the corners of its square left out" do
    avatar = Rails.root.join("tmp/year-recap-card-avatar-#{SecureRandom.hex(4)}.jpg").to_s
    MiniMagick::Tool.new(MiniMagick.imagemagick7? ? "magick" : "convert").tap { |tool| tool.size("300x200") << "xc:#ff0000" << avatar }.call

    described_class.new(card, avatar: avatar).write(path)

    centre = colour_at(540, described_class::AVATAR_TOP + (described_class::AVATAR_SIZE / 2))
    corner = colour_at(540 - (described_class::AVATAR_SIZE / 2) + 6, described_class::AVATAR_TOP + 6)
    expect(centre).to satisfy { |red, green, blue| red > 230 && green < 30 && blue < 30 }
    expect(corner).to satisfy { |red, _green, _blue| red < 80 }
  ensure
    FileUtils.rm_f(avatar)
  end

  it "draws the initial in a gold circle without an avatar" do
    draw

    expect(colour_at(540 - 40, described_class::AVATAR_TOP + 20)).to eq([ 0xd4, 0xaf, 0x37 ])
  end

  it "draws a card with only the required items" do
    image = draw("title" => nil, "streak_days" => nil, "achievements" => nil, "artist" => nil, "styles" => [], "score_counts" => [ 0 ] * 10)

    expect(image.dimensions).to eq([ 1080, 1350 ])
  end

  it "draws text ImageMagick would otherwise read as a file or expand" do
    image = draw("name" => "@no-such-file", "artist" => "100% \\n %[w]", "title" => "@етикетка")

    expect(image.dimensions).to eq([ 1080, 1350 ])
  end

  describe ".literal" do
    it "keeps a leading @ from reading a file" do
      expect(described_class.literal("@/app/.env")).to eq("\\@/app/.env")
    end

    it "keeps %-escapes and backslashes as written" do
      expect(described_class.literal("100% \\n %[w]")).to eq("100%% \\\\n %%[w]")
    end

    it "leaves other text alone" do
      expect(described_class.literal("Ой, o@k")).to eq("Ой, o@k")
    end
  end

  it "reports mini_magick's broken error message as a MiniMagick::Error" do
    allow_any_instance_of(MiniMagick::Tool).to receive(:call).and_raise(Encoding::CompatibilityError)

    expect { draw }.to raise_error(MiniMagick::Error, /@olya/)
  end
end
