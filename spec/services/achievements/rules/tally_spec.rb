require "rails_helper"

# What each counted-every-time achievement says. What they count is in
# instant_rules_spec.rb.
RSpec.describe Achievements::Rules::Tally do
  def rule(klass, title)
    klass.new(code: "x", title: title)
  end

  it "announces the first review as the achievement, each next one with the period's count, and losing them all" do
    critic = rule(Achievements::Rules::LongCritic, "Розгорнутий критик")

    expect(critic.goal).to be_nil
    expect(critic.line(:awarded, "@olya", 1)).to eq("🏆 @olya отримує ачівку «Розгорнутий критик»: оцінка від 200 символів цього тижня")
    expect(critic.line(:leveled, "@olya", 2)).to eq("📝 @olya знову розписує: 2 оцінки від 200 символів цього тижня")
    expect(critic.line(:leveled, "@olya", 5)).to eq("📝 @olya знову розписує: 5 оцінок від 200 символів цього тижня")
    expect(critic.line(:revoked, "@olya", nil)).to eq("↩️ @olya втрачає ачівку «Розгорнутий критик»: оцінок від 200 символів цього тижня не лишилось")
  end

  it "words Базікало, Блискавка and Археолог for their period" do
    chatterbox = rule(Achievements::Rules::Chatterbox, "Базікало")
    lightning = rule(Achievements::Rules::Lightning, "Блискавка")
    archaeologist = rule(Achievements::Rules::Archaeologist, "Археолог")

    expect(chatterbox.description).to eq("оцінка голосовим чи кружечком цього місяця")
    expect(chatterbox.line(:leveled, "@olya", 3)).to eq("🎙️ @olya знову базікає: 3 оцінки голосовим чи кружечком цього місяця")
    expect(lightning.line(:leveled, "@olya", 21)).to eq("⚡ @olya знову блискає: 21 оцінка протягом години після посилання цього тижня")
    expect(archaeologist.description).to eq("оцінка давнього релізу (понад 7 днів після посилання) цього тижня")
    expect(archaeologist.line(:leveled, "@olya", 2)).to eq("🏺 @olya знову копає: 2 оцінки давніх релізів (понад 7 днів після посилання) цього тижня")
    expect(archaeologist.line(:revoked, "@olya", nil)).to eq("↩️ @olya втрачає ачівку «Археолог»: оцінок давніх релізів (понад 7 днів після посилання) цього тижня не лишилось")
  end
end
