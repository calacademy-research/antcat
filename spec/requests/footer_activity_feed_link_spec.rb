# frozen_string_literal: true

require 'rails_helper'

# The activity feed is for signed-in users since 2026-12-08 (the scraper of 7 Dec 2026), so the footer offers it
# only to them: a visitor's click would end on the sign-in form.
describe "Footer link to the activity feed" do
  it "is not shown to visitors" do
    get page_path('about')

    expect(response).to have_http_status :ok
    expect(response.body).not_to include %(href="#{activities_path}")
  end

  it "is shown to signed-in users" do
    sign_in create(:user)
    get page_path('about')

    expect(response.body).to include %(href="#{activities_path}")
  end
end
