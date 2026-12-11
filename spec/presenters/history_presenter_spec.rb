# frozen_string_literal: true

require 'rails_helper'

describe HistoryPresenter, :relational_hi do
  subject(:presenter) { described_class.new(protonym.history_items) }

  let(:protonym) { create :protonym }

  describe "#grouped_items" do
    context 'without history items' do
      specify { expect(presenter.grouped_items).to eq [] }
    end

    describe 'ordering items with equal sort keys' do
      let!(:items) { Array.new(12) { create :history_item, :taxt, protonym: protonym } }

      before do
        items.shuffle.each_with_index { |item, index| item.update_columns(position: index + 1) }
      end

      it 'follows the positions set by editors' do
        expect(presenter.grouped_items.flat_map(&:items)).to eq items.sort_by { |item| item.reload.position }
      end
    end

    describe 'grouping items into taxts' do
      context 'with `TAXT` items' do
        let!(:item_1) { create :history_item, :taxt, protonym: protonym }
        let!(:item_2) { create :history_item, :taxt, protonym: protonym }

        it 'does not group them' do
          expect(presenter.grouped_items.map(&:items)).to eq [[item_1], [item_2]]
        end
      end

      context 'with `TYPE_SPECIMEN_DESIGNATION`' do
        context 'with subtype `LECTOTYPE_DESIGNATION`' do
          let!(:item_1) do
            create :history_item, :lectotype_designation, :with_1758_reference, protonym: protonym
          end
          let!(:item_2) do
            create :history_item, :lectotype_designation, :with_2000_reference, protonym: protonym
          end

          it 'does not group them' do
            expect(presenter.grouped_items.map(&:items)).to eq [[item_1], [item_2]]
          end
        end

        context 'with subtype `NEOTYPE_DESIGNATION`' do
          let!(:item_1) do
            create :history_item, :neotype_designation, :with_1758_reference, protonym: protonym
          end
          let!(:item_2) do
            create :history_item, :neotype_designation, :with_2000_reference, protonym: protonym
          end

          it 'does not group them' do
            expect(presenter.grouped_items.map(&:items)).to eq [[item_1], [item_2]]
          end
        end
      end

      context 'with `FORM_DESCRIPTIONS` items' do
        let!(:item_1) { create :history_item, :form_descriptions, :with_2000_reference, protonym: protonym }
        let!(:item_2) { create :history_item, :form_descriptions, :with_1758_reference, protonym: protonym }

        it 'groups them' do
          expect(presenter.grouped_items.map(&:items)).to eq [[item_2, item_1]]
        end
      end

      context 'with `COMBINATION_IN` items' do
        let(:object_taxon) { create :genus }

        let!(:item_1) do
          create :history_item, :combination_in, :with_2000_reference,
            protonym: protonym, object_taxon: object_taxon
        end
        let!(:item_2) do
          create :history_item, :combination_in, :with_1758_reference,
            protonym: protonym, object_taxon: object_taxon
        end

        it 'groups them by `object_taxon`' do
          expect(presenter.grouped_items.map(&:items)).to eq [[item_2, item_1]]
        end
      end

      # A name that returns to a genus it was in before: two lines, each where it stands
      # (Bradley Reynolds, 11 Dec 2026: Fulakora chilensis, catalog/507281).
      context 'with `COMBINATION_IN` items in the same genus that are not neighbours' do
        let(:genus) { create :genus }
        let(:other_genus) { create :genus }

        let!(:item_1) do
          create :history_item, :combination_in, :with_1758_reference, protonym: protonym, object_taxon: genus
        end
        let!(:item_2) do
          create :history_item, :combination_in, :with_1758_reference, protonym: protonym, object_taxon: other_genus
        end
        let!(:item_3) do
          create :history_item, :combination_in, :with_2000_reference, protonym: protonym, object_taxon: genus
        end

        it 'shows each run of neighbours as its own line, in the editors order' do
          expect(presenter.grouped_items.map(&:items)).to eq [[item_1], [item_2], [item_3]]
        end

        context 'when the editors put them next to each other' do
          before do
            item_1.update_columns(position: 1)
            item_3.update_columns(position: 2)
            item_2.update_columns(position: 3)
          end

          it 'groups them' do
            expect(presenter.grouped_items.map(&:items)).to eq [[item_1, item_3], [item_2]]
          end
        end
      end

      context 'with `STATUS_AS_SPECIES` items with another line between them' do
        let!(:item_1) { create :history_item, :status_as_species, :with_1758_reference, protonym: protonym }
        let!(:item_2) { create :history_item, :taxt, protonym: protonym }
        let!(:item_3) { create :history_item, :status_as_species, :with_2000_reference, protonym: protonym }

        it 'does not group them across the other line' do
          expect(presenter.grouped_items.map(&:items)).to eq [[item_1], [item_2], [item_3]]
        end
      end

      context 'with `COMBINATION_IN` items in the same genus, with and without `force_author_citation`' do
        let(:object_taxon) { create :genus }

        let!(:item_1) do
          create :history_item, :combination_in, :with_2000_reference,
            protonym: protonym, object_taxon: object_taxon
        end
        let!(:item_2) do
          create :history_item, :combination_in, :with_1758_reference, :force_author_citation,
            protonym: protonym, object_taxon: object_taxon
        end

        it 'does not group them' do
          expect(presenter.grouped_items.map(&:items)).to eq [[item_1], [item_2]]
        end
      end

      context 'with `JUNIOR_SYNONYM_OF` items' do
        let(:object_protonym) { create :protonym }

        let!(:item_1) do
          create :history_item, :junior_synonym_of, :with_2000_reference,
            protonym: protonym, object_protonym: object_protonym
        end
        let!(:item_2) do
          create :history_item, :junior_synonym_of, :with_1758_reference,
            protonym: protonym, object_protonym: object_protonym
        end
        let!(:item_3) do
          create :history_item, :junior_synonym_of, :with_1758_reference,
            protonym: protonym
        end

        it 'groups them by `object_protonym`' do
          expect(presenter.grouped_items.map(&:items)).to eq [[item_2, item_1], [item_3]]
        end

        context 'with `object` template' do
          subject(:presenter) { described_class.new(object_protonym.history_items_as_object, :object) }

          it 'groups them by `protonym` (subject protonym)' do
            expect(presenter.grouped_items.map(&:items)).to eq [[item_2, item_1]]
          end

          # Positions are per protonym, so items from different protonyms are not
          # ordered by position but by type, then chronologically.
          context 'with items from more than one protonym' do
            let(:other_protonym) { create :protonym }
            let!(:other_item) do
              create :history_item, :junior_synonym_of, :with_1758_reference,
                protonym: other_protonym, object_protonym: object_protonym
            end

            before do
              item_1.update_columns(position: 1)
              item_2.update_columns(position: 2)
              other_item.update_columns(position: 1)
              Reference.where(id: [item_1.reference_id, item_2.reference_id]).update_all(year: 2000)
            end

            it 'orders the groups chronologically, not by position' do
              expect(presenter.grouped_items.map(&:items)).to eq [[other_item], [item_1, item_2]]
            end
          end
        end
      end

      context 'with `SENIOR_SYNONYM` items' do
        let(:object_protonym) { create :protonym }

        let!(:item_1) do
          create :history_item, :senior_synonym_of, :with_2000_reference,
            protonym: protonym, object_protonym: object_protonym
        end
        let!(:item_2) do
          create :history_item, :senior_synonym_of, :with_1758_reference,
            protonym: protonym, object_protonym: object_protonym
        end

        it 'groups them by `object_protonym`' do
          expect(presenter.grouped_items.map(&:items)).to eq [[item_2, item_1]]
        end
      end

      context 'with `STATUS_AS_SPECIES` items' do
        let!(:item_1) do
          create :history_item, :status_as_species, :with_2000_reference, protonym: protonym
        end
        let!(:item_2) do
          create :history_item, :status_as_species, :with_1758_reference, protonym: protonym
        end

        it 'groups them' do
          expect(presenter.grouped_items.map(&:items)).to eq [[item_2, item_1]]
        end
      end

      context 'with `SUBSPECIES_OF` items' do
        let(:object_protonym) { create :protonym, :species_group }

        let!(:item_1) do
          create :history_item, :subspecies_of, :with_2000_reference,
            protonym: protonym, object_protonym: object_protonym
        end
        let!(:item_2) do
          create :history_item, :subspecies_of, :with_1758_reference,
            protonym: protonym, object_protonym: object_protonym
        end

        it 'groups them by `object_protonym`' do
          expect(presenter.grouped_items.map(&:items)).to eq [[item_2, item_1]]
        end
      end
    end

    describe 'sorting items inside grouped items' do
      context 'when item references have the same year' do
        let!(:item_20001201) do
          reference = create :any_reference, year: 2000, date: '20001201'
          create :history_item, :form_descriptions, protonym: protonym, reference: reference
        end
        let!(:item_20001116) do
          reference = create :any_reference, year: 2000, date: '20001116'
          create :history_item, :form_descriptions, protonym: protonym, reference: reference
        end
        let!(:item_200012) do
          reference = create :any_reference, year: 2000, date: '200012'
          create :history_item, :form_descriptions, protonym: protonym, reference: reference
        end

        before do
          item_20001201.update_columns(position: 1)
          item_20001116.update_columns(position: 2)
          item_200012.update_columns(position: 3)
        end

        it "keeps the editors' order within a year (reference dates are not used)" do
          expect(presenter.grouped_items.map(&:items)).to eq [
            [
              item_20001201,
              item_20001116,
              item_200012
            ]
          ]
        end

        context 'when editors reordered them' do
          before do
            item_200012.update_columns(position: 1)
            item_20001201.update_columns(position: 2)
            item_20001116.update_columns(position: 3)
          end

          it "follows the editors' order" do
            expect(presenter.grouped_items.map(&:items)).to eq [
              [
                item_200012,
                item_20001201,
                item_20001116
              ]
            ]
          end
        end

        context 'with items of several protonyms (shown "as object")' do
          subject(:presenter) { described_class.new(HistoryItem.where(id: items.map(&:id))) }

          let(:items) { [item_20001201, item_20001116, item_200012, other_item] }
          let!(:other_item) do
            reference = create :any_reference, year: 2000, date: '20001120'
            create :history_item, :form_descriptions, reference: reference
          end

          it 'uses reference date as the tie-breaker' do
            expect(presenter.grouped_items.map(&:items)).to eq [
              [
                item_20001116,
                other_item,
                item_200012,
                item_20001201
              ]
            ]
          end
        end
      end

      context 'when item references have different years' do
        let!(:item_2001) do
          create :history_item, :form_descriptions, protonym: protonym, reference: create(:any_reference, year: 2001)
        end
        let!(:item_1999) do
          create :history_item, :form_descriptions, protonym: protonym, reference: create(:any_reference, year: 1999)
        end

        before do
          item_2001.update_columns(position: 1)
          item_1999.update_columns(position: 2)
        end

        it "sorts them by year, whatever the editors' order" do
          expect(presenter.grouped_items.map(&:items)).to eq [[item_1999, item_2001]]
        end
      end

      context 'when item references have the same year and date' do
        let!(:item_200011_1) do
          reference = create :any_reference, year: 2000, date: '200011'
          create :history_item, :form_descriptions, protonym: protonym, reference: reference
        end
        let!(:item_200011_2) do
          reference = create :any_reference, year: 2000, date: '200011'
          create :history_item, :form_descriptions, protonym: protonym, reference: reference
        end

        before do
          item_200011_2.update_columns(position: 1)
          item_200011_1.update_columns(position: 2)
        end

        it "uses the editors' order as the tie-breaker" do
          expect(presenter.grouped_items.map(&:items)).to eq [
            [
              item_200011_2,
              item_200011_1
            ]
          ]
        end
      end

      # No groupable type has an optional reference, so a group never mixes items with
      # and without one; these two items are separate groups ordered by position.
      context 'when item references are optional (not required)' do
        let!(:item_1) { create :history_item, :homonym_replaced_by, :with_reference, protonym: protonym }
        let!(:item_2) { create :history_item, :homonym_replaced_by, protonym: protonym }

        it 'orders items with and without references by position' do
          expect(presenter.grouped_items.map(&:items)).to eq [[item_1], [item_2]]
        end
      end

      context 'with unparsable reference dates' do
        let(:reference_1) { create :any_reference, year: 2001 }
        let(:reference_2) { create :any_reference, year: 2001, date: '20010100' }

        let!(:item_1) { create :history_item, :form_descriptions, protonym: protonym, reference: reference_1 }
        let!(:item_2) { create :history_item, :form_descriptions, protonym: protonym, reference: reference_2 }

        before do
          reference_1.update_columns(date: '20010600<')
        end

        it 'positions unparasable dates first' do
          expect(presenter.grouped_items.map(&:taxt)).to eq [
            "#{item_1.citation_taxt} (#{item_1.text_value}); #{item_2.citation_taxt} (#{item_2.text_value})."
          ]
        end
      end
    end

    describe 'sorting grouped taxts' do
      context 'with `TAXT` items' do
        let!(:item_1) { create :history_item, :taxt, taxt: 'pos 3', protonym: protonym }
        let!(:item_2) { create :history_item, :taxt, taxt: 'pos 1', protonym: protonym }
        let!(:item_3) { create :history_item, :taxt, taxt: 'pos 2', protonym: protonym }

        before do
          item_1.update_columns(position: 3)
          item_2.update_columns(position: 1)
          item_3.update_columns(position: 2)
        end

        it 'sort taxt items by their position' do
          # Make sure positions are not auto updated for this spec.
          expect(protonym.history_items.pluck(:id, :position, :taxt)).to eq [
            [item_2.id, 1, 'pos 1'],
            [item_3.id, 2, 'pos 2'],
            [item_1.id, 3, 'pos 3']
          ]

          expect(presenter.grouped_items.map(&:taxt)).to eq [
            'pos 1',
            'pos 2',
            'pos 3'
          ]
        end
      end

      context 'with relational items' do
        let(:object_protonym) { create :protonym }

        let!(:item_1) do
          create :history_item, :senior_synonym_of, protonym: protonym, object_protonym: object_protonym
        end
        let!(:item_2) { create :history_item, :form_descriptions, protonym: protonym }

        it 'sorts grouped taxts by the positions set by editors, not by type' do
          expect(presenter.grouped_items.map(&:taxt)).to eq [
            "Senior synonym of #{Taxt.prott(object_protonym.id)}: #{item_1.citation_taxt}.",
            "#{item_2.citation_taxt} (#{item_2.text_value})."
          ]
        end
      end

      context 'with relational items among `TAXT` items' do
        let(:object_taxon) { create :genus }

        let!(:item_1) { create :history_item, :taxt, taxt: 'pos 1', protonym: protonym }
        let!(:item_2) { create :history_item, :taxt, taxt: 'pos 2', protonym: protonym }
        let!(:item_3) do
          create :history_item, :combination_in, :with_2000_reference,
            protonym: protonym, object_taxon: object_taxon
        end
        let!(:item_4) { create :history_item, :taxt, taxt: 'pos 4', protonym: protonym }

        # Positions differ from creation (id) order, so the spec fails if the code sorts by id.
        before do
          item_3.update_columns(position: 1)
          item_1.update_columns(position: 2)
          item_4.update_columns(position: 3)
          item_2.update_columns(position: 4)
        end

        it 'keeps relational items where editors put them' do
          expect(presenter.grouped_items.map(&:items)).to eq [[item_3], [item_1], [item_4], [item_2]]
        end
      end

      context 'with a group whose items are not next to each other' do
        let(:object_taxon) { create :genus }

        let!(:item_1) { create :history_item, :taxt, taxt: 'pos 1', protonym: protonym }
        let!(:item_2) do
          create :history_item, :combination_in, :with_2000_reference,
            protonym: protonym, object_taxon: object_taxon
        end
        let!(:item_3) { create :history_item, :taxt, taxt: 'pos 3', protonym: protonym }
        let!(:item_4) do
          create :history_item, :combination_in, :with_1758_reference,
            protonym: protonym, object_taxon: object_taxon
        end

        # Since 11 Dec 2026 only neighbours form a line (a name that returns to a genus).
        it 'shows each item where it stands' do
          expect(presenter.grouped_items.map(&:items)).to eq [[item_1], [item_2], [item_3], [item_4]]
        end

        context 'when the editors put the group\'s items next to each other' do
          before do
            item_1.update_columns(position: 4)
            item_2.update_columns(position: 2)
            item_3.update_columns(position: 1)
            item_4.update_columns(position: 3)
          end

          it 'groups them, with citations in chronological order, where the editors put them' do
            expect(presenter.grouped_items.map(&:items)).to eq [[item_3], [item_4, item_2], [item_1]]
          end
        end
      end
    end
  end
end
