# frozen_string_literal: true

require 'rails_helper'

# The button on the emailed link's page, clicked in a real browser (headless Chrome), with forgery protection on as
# in production. Reported 2026-11-23 (#1633): the button answered "The change you wanted was rejected (HTTP 422)" for
# everyone. A browser posts a form from a `no-referrer` page with `Origin: null`, which Rails' origin check refuses;
# request specs send no Origin header at all, so only a browser shows it.
feature "Show my API key button", :js, :protect_from_forgery do
  feature "Visitor", as: :visitor do
    before do
      Settings.api_keys.enabled = true # reset after every example (`Config.reload!` in spec/support/rspec.rb)
      install_js_error_collector
    end

    scenario "Pressing the button on the link's page shows the key" do
      api_key = create :api_key
      token = api_key.new_confirmation_token
      api_key.save!

      visit confirm_api_key_path(token: token)
      click_button "Show my API key"

      expect(page).to have_text "Your API key:"
      expect(page).to have_no_text "The change you wanted was rejected"
      expect(page).to have_css "code#api-key", text: /\A#{Regexp.escape(ApiKey::KEY_PREFIX)}/o
      expect(api_key.reload.status).to eq ApiKey::ACTIVE
      expect_no_js_errors
    end
  end
end
