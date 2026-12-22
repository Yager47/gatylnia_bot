require "rails_helper"

# Draws real PNGs, like spec/services/camerton/year_recap_card_spec.rb.
RSpec.describe Gatylnia::YearRecapCard do
  let(:card) do
    {
      "name" => "Боря · @olya", "year" => 2026, "title" => "Барон Фаянсовий", "winner" => false, "gatos" => 301,
      "gato_months" => [ 30, 24, 20, 25, 31, 28, 22, 26, 24, 25, 23, 23 ], "gato_record" => 4, "gato_streak" => 16,
      "coffee" => 98, "push_ups" => 2, "points" => 24_100
    }
  end
  let(:path) { Rails.root.join("tmp/gato-recap-card-spec-#{SecureRandom.hex(4)}.png").to_s }

  after { FileUtils.rm_f(path) }

  def draw(overrides = {})
    described_class.new(card.merge(overrides)).write(path)
    MiniMagick::Image.open(path)
  end

  # The colour at x, y as [red, green, blue], 0 to 255.
  def colour_at(x, y)
    tool = MiniMagick::Tool.new(MiniMagick.imagemagick7? ? "magick" : "convert")
    tool << path
    tool.crop("1x1+#{x}+#{y}").depth(8)
    tool << "txt:-"
    tool.call[/#(\h{6})/, 1].scan(/../).map { |hex| hex.to_i(16) }
  end

  it "draws a 1080×1350 PNG without the award" do
    image = draw

    expect(image.dimensions).to eq([ 1080, 1350 ])
    expect(colour_at(345, 454)).not_to eq([ 0xd4, 0xaf, 0x37 ])
    expect(colour_at(14, 675)).not_to eq([ 0xd4, 0xaf, 0x37 ])
  end

  it "gives Гатун року the award and a frame" do
    draw("winner" => true)

    expect(colour_at(345, 454)).to eq([ 0xd4, 0xaf, 0x37 ])
    expect(colour_at(14, 675)).to eq([ 0xd4, 0xaf, 0x37 ])
  end

  it "draws a year with nothing but coffee, a missing title and a debt" do
    image = draw("title" => nil, "gatos" => 0, "gato_months" => [ 0 ] * 12, "gato_record" => 0, "gato_streak" => 0, "points" => -1_250)

    expect(image.dimensions).to eq([ 1080, 1350 ])
  end

  it "fits the longest pseudonym and username on the card" do
    draw("name" => "#{'Щ' * 32} · @#{'w' * 32}")

    expect(colour_at(20, 300)).to satisfy { |red, _green, _blue| red < 80 }
  end
end
