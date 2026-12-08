# frozen_string_literal: true

require 'rails_helper'

describe ActivitiesController do
  describe "forbidden actions" do
    # Since 2026-12-08 the feed is for signed-in users (the scraper of 7 Dec 2026).
    context "when not signed in", as: :visitor do
      specify { expect(get(:index)).to redirect_to_signin_form }

      it "does not answer filtered requests either" do
        get :index, params: { trackable_type: 'HistoryItem', trackable_id: 1 }
        expect(response).to redirect_to_signin_form
      end

      specify { expect(get(:show, params: { id: 1 })).to redirect_to_signin_form }
    end

    context "when signed in as a user", as: :user do
      specify { expect(delete(:destroy, params: { id: 1 })).to have_http_status :forbidden }
    end

    context "when signed in as an editor", as: :editor do
      specify { expect(delete(:destroy, params: { id: 1 })).to have_http_status :forbidden }
    end

    context "when signed in as an superadmin", as: :superadmin do
      specify { expect(delete(:destroy, params: { id: 1 })).to have_http_status :forbidden }
    end
  end

  describe "GET index", as: :user do
    specify { expect(get(:index)).to render_template :index }
  end

  describe "GET show", as: :user do
    let!(:activity) { create :activity }

    it "renders the index view" do
      get :show, params: { id: activity.id }
      expect(response).to render_template :index
    end
  end

  describe "DELETE destroy", as: :developer do
    let!(:activity) { create :activity }

    it 'deletes the activity' do
      expect { delete(:destroy, params: { id: activity.id }) }.to change { Activity.count }.by(-1)
    end
  end
end
