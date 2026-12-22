# Specs of the жмихкоїни rules from before Zhmykhcoins::NEW_RULES_FROM:
# :old_coin_rules keeps them on those rules whatever today's date is.
RSpec.configure do |config|
  config.before(:each, :old_coin_rules) do
    stub_const("Zhmykhcoins::NEW_RULES_FROM", Time.zone.local(3000))
  end
end
