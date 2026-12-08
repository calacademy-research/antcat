# frozen_string_literal: true

require 'rails_helper'

describe HistoryItems::HistoriesController do
  let!(:history_item) { create :history_item, :taxt }

  # Since 2026-12-08 for signed-in users, with the page of a single history item (the scraper of 7 Dec 2026).
  describe "forbidden actions" do
    context "when not signed in", as: :visitor do
      specify { expect(get(:show, params: { history_item_id: history_item.id })).to redirect_to_signin_form }
    end
  end

  describe "GET show", as: :user do
    specify { expect(get(:show, params: { history_item_id: history_item.id })).to render_template :show }
  end
end
