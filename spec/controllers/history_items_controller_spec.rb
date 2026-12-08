# frozen_string_literal: true

require 'rails_helper'

describe HistoryItemsController do
  describe "forbidden actions" do
    # Since 2026-12-08 the page of a single item is for signed-in users (the scraper of 7 Dec 2026); the list
    # stays open.
    context "when not signed in", as: :visitor do
      let!(:history_item) { create :history_item, :taxt }

      specify { expect(get(:show, params: { id: history_item.id })).to redirect_to_signin_form }
      specify { expect(get(:index)).to have_http_status :ok }
    end

    context "when signed in as a user", as: :user do
      specify { expect(get(:new, params: { protonym_id: 1 })).to have_http_status :forbidden }
      specify { expect(get(:edit, params: { id: 1 })).to have_http_status :forbidden }
      specify { expect(post(:create, params: { protonym_id: 1 })).to have_http_status :forbidden }
      specify { expect(put(:update, params: { id: 1 })).to have_http_status :forbidden }
    end

    context "when signed in as a helper editor", as: :helper do
      specify { expect(delete(:destroy, params: { id: 1 })).to have_http_status :forbidden }
    end
  end

  describe "GET show", as: :user do
    let!(:history_item) { create :history_item, :taxt }

    specify { expect(get(:show, params: { id: history_item.id })).to render_template :show }
  end

  describe "POST create", as: :helper do
    let!(:protonym) { create :protonym }

    describe 'creating history items (general functionality)' do
      let!(:history_item_params) do
        {
          taxt: 'content'
        }
      end

      it 'creates a activity' do
        expect do
          post(:create, params: { protonym_id: protonym.id, history_item: history_item_params, edit_summary: 'added' })
        end.to change { Activity.where(event: Activity::CREATE).count }.by(1)

        activity = Activity.last
        history_item = HistoryItem.last
        expect(activity.trackable).to eq history_item
        expect(activity.edit_summary).to eq "added"
        expect(activity.parameters).to eq(protonym_id: history_item.protonym_id)
      end

      describe 'param `redirect_back_url`' do
        let(:params) do
          {
            protonym_id: protonym.id,
            history_item: history_item_params,
            redirect_back_url: redirect_back_url
          }
        end

        context 'without `redirect_back_url`' do
          let(:redirect_back_url) { '' }

          specify do
            post :create, params: params
            expect(response).to redirect_to(protonym_path(protonym))
          end
        end

        context 'with `redirect_back_url`' do
          let(:redirect_back_url) { reference_path(Reference.first) }

          specify do
            post :create, params: params
            expect(response).to redirect_to(redirect_back_url)
          end
        end

        context 'with `redirect_back_url` on another site' do
          let(:redirect_back_url) { 'https://example.com/elsewhere' }

          it 'goes to the protonym and saves the item once' do
            expect { post :create, params: params }.to change { HistoryItem.count }.by(1)
            expect(response).to redirect_to(protonym_path(protonym))
          end
        end
      end
    end

    describe 'creating taxt history items' do
      let(:history_item_params) do
        {
          taxt: 'content'
        }
      end

      it 'creates a history item' do
        expect do
          post(:create, params: { protonym_id: protonym.id, history_item: history_item_params })
        end.to change { HistoryItem.count }.by(1)

        history_item = HistoryItem.last
        expect(history_item.type).to eq History::Definitions::TAXT
        expect(history_item.taxt).to eq history_item_params[:taxt]
      end
    end

    describe 'creating relational history items' do
      let(:reference) { create :any_reference }
      let(:object_protonym) { create :protonym }
      let(:history_item_params) do
        {
          type: History::Definitions::JUNIOR_SYNONYM_OF,
          object_protonym_id: object_protonym.id,
          reference_id: reference.id,
          pages: '149'
        }
      end

      it 'creates a history item' do
        expect do
          post(:create, params: { protonym_id: protonym.id, history_item: history_item_params })
        end.to change { HistoryItem.count }.by(1)

        history_item = HistoryItem.last
        expect(history_item.type).to eq History::Definitions::JUNIOR_SYNONYM_OF
        expect(history_item.taxt).to eq nil
        expect(history_item.reference).to eq reference
        expect(history_item.pages).to eq '149'
        expect(history_item.object_protonym).to eq object_protonym
      end
    end
  end

  describe "PUT update", as: :helper do
    describe 'creating an item' do
      let!(:history_item) { create :history_item, :taxt }
      let(:history_item_params) do
        {
          taxt: 'content',
          rank: Rank::SUBFAMILY
        }
      end

      it 'updates the history item' do
        expect(history_item.taxt).not_to eq history_item_params[:taxt]
        expect(history_item.rank).not_to eq history_item_params[:rank]

        put(:update, params: { id: history_item.id, history_item: history_item_params })

        history_item.reload
        expect(history_item.taxt).to eq history_item_params[:taxt]
        expect(history_item.rank).to eq history_item_params[:rank]
      end

      it 'creates an activity' do
        expect do
          params = { id: history_item.id, history_item: history_item_params, edit_summary: 'Duplicate' }
          put :update, params: params
        end.to change { Activity.where(event: Activity::UPDATE, trackable: history_item).count }.by(1)

        activity = Activity.last
        expect(activity.edit_summary).to eq "Duplicate"
        expect(activity.parameters).to eq(protonym_id: history_item.protonym_id)
      end

      it 'updates the history item via JSON (inline taxt editor)' do
        put :update, params: { id: history_item.id, history_item: { taxt: 'content' }, edit_summary: 'Inline' }, as: :json

        expect(response).to have_http_status :ok
        expect(history_item.reload.taxt).to eq 'content'
        expect(response.parsed_body['content']).to be_present
      end

      it 'renders the inline editor for an emendation (its own edit template)' do
        emendation = create :history_item, :unjustified_emendation
        put :update, params: { id: emendation.id, history_item: { pages: '12' } }, as: :json

        expect(response).to have_http_status :ok
        expect(emendation.reload.pages).to eq '12'
        expect(response.parsed_body['content']).to include 'Emended spelling'
      end

      it 'saves the kind, spelling and record of an emendation from the inline editor' do
        emendation = create :history_item, :emendation
        record = create :genus, :unjustified_emendation, current_taxon: create(:genus, protonym: emendation.protonym)
        params = {
          subtype: History::Definitions::EMENDATION_UNJUSTIFIED, text_value: record.name.epithet, object_taxon_id: record.id
        }
        put :update, params: { id: emendation.id, history_item: params }, as: :json

        expect(response).to have_http_status :ok
        expect(emendation.reload).to have_attributes(params)
      end

      it 'raises when `history_item` has no permitted keys (rendered as 400 Bad Request)' do
        expect { put(:update, params: { id: history_item.id, history_item: { unknown: 'x' } }) }.
          to raise_error(ActionController::ParameterMissing)
      end
    end

    describe "changing an items's position" do
      let!(:protonym) { create :protonym }
      let!(:history_item_1) { create :history_item, :taxt, protonym: protonym }
      let!(:history_item_2) { create :history_item, :taxt, protonym: protonym }
      let!(:history_item_3) { create :history_item, :taxt, protonym: protonym }
      let(:history_item_params) do
        {
          position: 3
        }
      end

      it "updates the position and re-orders other items" do
        history_item_1.reload
        history_item_2.reload
        history_item_3.reload

        expect(protonym.history_items.pluck(:id, :position, :position)).to eq(
          [
            [history_item_1.id, history_item_1.position, 1],
            [history_item_2.id, history_item_2.position, 2],
            [history_item_3.id, history_item_3.position, 3]
          ]
        )

        put(:update, params: { id: history_item_2.id, history_item: history_item_params })

        history_item_1.reload
        history_item_2.reload
        history_item_3.reload

        expect(protonym.history_items.pluck(:id, :position, :position)).to eq(
          [
            [history_item_1.id, history_item_1.position, 1],
            [history_item_3.id, history_item_3.position, 2],
            [history_item_2.id, history_item_2.position, 3]
          ]
        )
      end
    end

    describe 'param `redirect_back_url`' do
      let!(:history_item) { create :history_item, :taxt }
      let(:history_item_params) do
        {
          taxt: 'content'
        }
      end
      let(:params) do
        {
          id: history_item.id,
          history_item: history_item_params,
          redirect_back_url: redirect_back_url
        }
      end

      context 'without `redirect_back_url`' do
        let(:redirect_back_url) { '' }

        specify do
          post :update, params: params
          expect(response).to redirect_to(history_item_path(history_item))
        end
      end

      context 'with `redirect_back_url`' do
        let(:redirect_back_url) { reference_path(Reference.first) }

        specify do
          post :update, params: params
          expect(response).to redirect_to(redirect_back_url)
        end
      end

      context 'with `redirect_back_url` on another site' do
        let(:redirect_back_url) { 'javascript:alert(1)' }

        specify do
          post :update, params: params
          expect(response).to redirect_to(history_item_path(history_item))
        end
      end
    end
  end

  describe "DELETE destroy", as: :editor do
    let!(:history_item) { create :history_item, :taxt }

    it 'deletes the history item' do
      expect { delete(:destroy, params: { id: history_item.id }) }.to change { HistoryItem.count }.by(-1)
    end

    it 'creates an activity' do
      expect { delete(:destroy, params: { id: history_item.id, edit_summary: 'Duplicate' }) }.
        to change { Activity.where(event: Activity::DESTROY, trackable: history_item).count }.by(1)

      activity = Activity.last
      expect(activity.edit_summary).to eq "Duplicate"
      expect(activity.parameters).to eq(protonym_id: history_item.protonym_id)
    end
  end

  describe "GET index, limits for visitors" do
    context 'when not signed in', as: :visitor do
      it 'caps `per_page`' do
        get :index, params: { per_page: 500 }
        expect(assigns(:history_items).per_page).to eq ApplicationController::MAX_PER_PAGE_FOR_VISITORS
      end

      it 'requires signing in for REGEXP searches' do
        get :index, params: { q: 'a.*b', search_type: 'REGEXP' }
        expect(response).to redirect_to new_user_session_path
      end

      it 'allows LIKE searches' do
        get :index, params: { q: 'pizza', search_type: 'LIKE' }
        expect(response).to have_http_status :ok
      end
    end

    context 'when signed in', as: :user do
      it 'allows REGEXP searches' do
        get :index, params: { q: 'a.*b', search_type: 'REGEXP' }
        expect(response).to have_http_status :ok
      end
    end
  end
end
