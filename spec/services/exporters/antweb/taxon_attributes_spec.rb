# frozen_string_literal: true

require 'rails_helper'

describe Exporters::Antweb::TaxonAttributes do
  include AntwebTestLinksHelpers

  describe 'constants' do
    specify do
      expect(described_class::FORMICIDAE).to eq 'Formicidae'
    end
  end

  describe "#call" do
    describe "[0]: `antcat_id`" do
      let(:taxon) { create :family }

      specify { expect(described_class[taxon][:antcat_id]).to eq taxon.id }
    end

    describe "[8]: `author date html`" do
      let(:taxon) { create :family }

      specify do
        reference = taxon.authorship_reference
        expect(described_class[taxon][:author_date_html]).
          to eq %(<span title="#{reference.decorate.plain_text}">#{reference.key_with_suffixed_year}</span>)
      end
    end

    describe "[11]: `status`" do
      let(:taxon) { create :family }

      specify { expect(described_class[taxon][:status]).to eq taxon.status }
    end

    describe "[12]: `available`" do
      context "when taxon is valid" do
        let(:taxon) { create :family }

        specify { expect(described_class[taxon][:available]).to eq true }
      end

      # Availability of the name (ICZN), not validity: AntWeb reads this column as "available".
      context "when taxon is a junior synonym (an available name)" do
        let(:taxon) { create :family, :synonym }

        specify { expect(described_class[taxon][:available]).to eq true }
      end

      context "when taxon is a junior homonym (an available name)" do
        let(:taxon) { create :species, :homonym }

        specify { expect(described_class[taxon][:available]).to eq true }
      end

      context "when taxon is unavailable" do
        let(:taxon) { create :species, :unavailable }

        specify { expect(described_class[taxon][:available]).to eq false }
      end

      context "when taxon is an unavailable misspelling" do
        let(:taxon) { create :species, :unavailable_misspelling, current_taxon: create(:species) }

        specify { expect(described_class[taxon][:available]).to eq false }
      end

      context "when taxon is an obsolete combination of an unavailable name" do
        let(:unavailable) { create :species, :unavailable }
        let(:taxon) { create :species, :obsolete_combination, current_taxon: unavailable }

        specify { expect(described_class[taxon][:available]).to eq false }
      end

      context "when taxon is an obsolete combination of a valid name" do
        let(:taxon) { create :species, :obsolete_combination, current_taxon: create(:species) }

        specify { expect(described_class[taxon][:available]).to eq true }
      end
    end

    describe "[13]: `current valid name`" do
      context "when taxon has no `current_taxon`" do
        let(:taxon) { create :genus }

        specify { expect(described_class[taxon][:current_valid_name]).to eq nil }
      end

      context "when taxon has a `current_taxon`" do
        let(:current_taxon) { create :genus }
        let(:taxon) { create :genus, :synonym, current_taxon: current_taxon }

        it "exports the current valid name of the taxon" do
          expect(described_class[taxon][:current_valid_name]).to eq "#{current_taxon.subfamily.name.name} #{current_taxon.name.name}"
        end
      end

      context "when `current_taxon` is itself not valid (obsolete combination of a junior synonym)" do
        let(:valid_taxon) { create :genus }
        let(:synonym) { create :genus, :synonym, current_taxon: valid_taxon }
        let(:taxon) { create :genus, :obsolete_combination, current_taxon: synonym }

        it "exports the terminal valid name, not the intermediate synonym" do
          expect(described_class[taxon][:current_valid_name]).to eq "#{valid_taxon.subfamily.name.name} #{valid_taxon.name.name}"
        end
      end

      context "when the current taxon is an infrasubspecies (unavailable quadrinomial)" do
        let(:infrasubspecies) { create :infrasubspecies, :unavailable }
        let(:taxon) { create :subspecies, :obsolete_combination, current_taxon: infrasubspecies }

        it "exports it with the subfamily of its genus" do
          expect(described_class[taxon][:current_valid_name]).
            to eq "#{Exporters::Antweb::TaxonomicAttributes[infrasubspecies.genus][:subfamily]} " \
                  "#{infrasubspecies.name.name}"
          expect(described_class[taxon][:available]).to eq false
        end
      end

      context "when the valid name is in another subfamily (obsolete combination from an old placement)" do
        let(:old_subfamily) { create :subfamily }
        let(:new_subfamily) { create :subfamily }
        let(:valid_taxon) { create :species, genus: create(:genus, subfamily: new_subfamily, tribe: nil) }
        let(:taxon) do
          create :species, :obsolete_combination, current_taxon: valid_taxon,
            genus: create(:genus, subfamily: old_subfamily, tribe: nil)
        end

        it "gives the subfamily of the valid name" do
          expect(described_class[taxon][:current_valid_name]).
            to eq "#{new_subfamily.name.name} #{valid_taxon.name.name}"
        end
      end
    end

    # So that AntWeb knows when to use parentheses around authorship.
    describe "[14]: `original combination`" do
      context "when taxon is an original combination" do
        let(:taxon) { create :genus, :original_combination }

        specify { expect(described_class[taxon][:original_combination]).to eq true }
      end

      context "when taxon is not an original combination" do
        let(:taxon) { create :genus }

        specify { expect(described_class[taxon][:original_combination]).to eq false }
      end
    end

    describe "[15]: `was original combination`" do
      context "when there was no recombining" do
        let(:taxon) { create :family }

        specify { expect(described_class[taxon][:was_original_combination]).to eq nil }
      end

      context "when there has been some recombining" do
        let(:recombination) { create :species }
        let(:original_combination) do
          create :species, :obsolete_combination, :original_combination, current_taxon: recombination
        end

        before do
          recombination.protonym.name = original_combination.name
          recombination.save!
        end

        it "returns the protonym" do
          expect(described_class[recombination][:was_original_combination]).to eq original_combination.name.name
        end
      end
    end

    describe "[16]: `fossil`" do
      context "when taxon is not fossil" do
        let(:taxon) { create :family }

        specify { expect(described_class[taxon][:fossil]).to eq false }
      end

      context "when taxon is fossil" do
        let(:taxon) { create :family, protonym: create(:protonym, :family_group, :fossil) }

        specify { expect(described_class[taxon][:fossil]).to eq true }
      end
    end

    describe "[17]: `taxonomic history html` (child lists only)" do
      let(:taxon) { create :subfamily }
      let!(:tribe) { create :tribe, subfamily: taxon }

      specify do
        expect(described_class[taxon][:taxonomic_history_html]).
          to include(%(<div><span class="caption">Tribes of #{taxon.name_cache}</span>: #{antweb_taxon_link(tribe)}</div>))
      end
    end

    describe "[17]: `taxonomic history html` (locality)" do
      let(:taxon) { create :species }

      before { taxon.protonym.update!(locality: 'Madagascar (<img src=x onerror=alert(1)>)') }

      it "escapes HTML in the protonym locality" do
        history_html = described_class[taxon][:taxonomic_history_html]

        expect(history_html).to include "MADAGASCAR (&lt;img src=x onerror=alert(1)&gt;)."
        expect(history_html).not_to include "<img"
      end
    end

    describe "[17]: `taxonomic history html`", :relational_hi do
      let(:taxon) { create :genus, hol_id: 9999 }
      let!(:type_species) { create :species, genus: taxon }
      let(:taxt_reference) { create :any_reference }

      before do
        taxon.protonym.type_name = create :type_name, :by_monotypy, taxon: type_species
        create :history_item, :taxt, protonym: taxon.protonym, taxt: "Taxon: #{Taxt.tax(type_species.id)}"
        taxon.reference_sections.create!(title_taxt: "Title", references_taxt: "#{Taxt.ref(taxt_reference.id)}: 766")
      end

      it "formats a taxon's history for AntWeb" do
        expect(described_class[taxon][:taxonomic_history_html]).to eq(
          %(<div class="antcat_taxon">) +
            # Statistics.
            %(<p>Extant: 1 valid species</p>) +

            # Protonym synopsis.
            %(<div>) +
              # Protonym.
              %(<b><i>#{taxon.protonym.name.name}</i></b> ) +

              # Authorship.
              AntwebFormatter.link_to_reference(taxon.authorship_reference) +
              %(: #{taxon.protonym.authorship.pages}. ) +

              # Type.
              %(Type-species: #{antweb_taxon_link(type_species)}, by monotypy.  ) +

              # Links.
              %(#{antweb_taxon_link_with_label(taxon, 'AntCat')} ) +
              %(<a class="external-link" href="https://www.antwiki.org/wiki/#{taxon.name_cache}">AntWiki</a>) +
            %(</div>) +

            # History items.
            %(<p><b>Taxonomic history</b></p>) +
            %(<div>) +
              %(<div>Taxon: #{antweb_taxon_link(type_species)}</div>) +
            %(</div>) +

            # Reference sections.
            %(<div>) +
              %(<div>) +
                %(<div>Title</div>) +
                %(<div>#{AntwebFormatter.link_to_reference(taxt_reference)}: 766</div>) +
              %(</div>) +
            %(</div>) +
          %(</div>)
        )
      end
    end

    describe "[18]: `reference id`" do
      let(:taxon) { create :family }

      it "returns the ID of the protonym's authorship reference" do
        expect(described_class[taxon][:reference_id]).to eq taxon.authorship_reference.id
      end
    end

    describe "[19]: `bioregion`" do
      let(:protonym) { create :protonym, :species_group, bioregion: Protonym::NEARCTIC_REGION }
      let(:taxon) { create :species, protonym: protonym }

      specify { expect(described_class[taxon][:bioregion]).to eq Protonym::NEARCTIC_REGION }
    end

    describe "[20]: `country`" do
      let(:taxon) { create :species, protonym: create(:protonym, :species_group, locality: 'Canada') }

      specify { expect(described_class[taxon][:country]).to eq 'Canada' }
    end

    describe "[21]: `current valid rank`" do
      let(:taxon) { create :subfamily }

      specify { expect(described_class[taxon][:current_valid_rank]).to eq Rank::SUBFAMILY }
    end

    describe "[23]: `current valid parent`" do
      let(:subfamily) { create :subfamily }
      let(:tribe) { create :tribe, subfamily: subfamily }
      let(:genus) { create :genus, tribe: tribe, subfamily: subfamily }

      context 'when taxon is a subfamily' do
        context 'when subfamily has no family' do
          let(:subfamily) { create :subfamily, :without_family }

          it "defaults to Formicidae" do
            expect(described_class[subfamily][:current_valid_parent]).to eq described_class::FORMICIDAE
          end
        end

        context 'when subfamily has a family' do
          let(:subfamily) { create :subfamily, :with_family }

          it "returns the family" do
            expect(described_class[subfamily][:current_valid_parent]).to eq subfamily.family.name_cache
          end
        end
      end

      context 'when taxon is a tribe' do
        let(:taxon) { create :tribe, subfamily: subfamily }

        it "returns the subfamily" do
          expect(described_class[taxon][:current_valid_parent]).to eq subfamily.name_cache
        end
      end

      context 'when taxon is a genus' do
        context 'when genus has no subfamily' do
          let(:taxon) { create :genus, tribe: nil, subfamily: nil }

          it "defaults to Formicidae" do
            expect(described_class[taxon][:current_valid_parent]).to eq described_class::FORMICIDAE
          end
        end

        context 'when genus has a tribe' do
          let(:taxon) { create :genus, tribe: tribe }

          it "returns the tribe" do
            expect(described_class[taxon][:current_valid_parent]).to eq tribe.name_cache
          end
        end

        context 'when genus has no tribe' do
          let(:taxon) { create :genus, subfamily: subfamily, tribe: nil }

          it "returns the subfamily" do
            expect(described_class[taxon][:current_valid_parent]).to eq subfamily.name_cache
          end
        end
      end

      context 'when taxon is a species' do
        context 'when species has a subgenus' do
          let(:subgenus) { create :subgenus, genus: genus }
          let(:taxon) { create :species, genus: genus, subgenus: subgenus }

          it "skips subgenus and returns the genus" do
            expect(described_class[taxon][:current_valid_parent]).to eq genus.name_cache
          end
        end
      end

      context 'when taxon is a subspecies' do
        let(:species) { create :species, name_string: 'Atta betta', genus: genus, subfamily: subfamily }
        let(:taxon) { create :subspecies, species: species }

        it "handles a taxon's species" do
          expect(described_class[taxon][:current_valid_parent]).to eq 'Atta betta'
        end
      end

      context 'when taxon is a synonym' do
        let(:senior) { create :genus }
        let(:taxon) do
          junior = create :genus, :synonym, current_taxon: senior
          create :species, genus: junior
        end

        specify { expect(described_class[taxon][:current_valid_parent]).to eq senior.name_cache }
      end

      context 'when taxon is an obsolete combination' do
        let(:old_genus) { create :genus }
        let(:new_genus) { create :genus }
        let(:valid_taxon) { create :species, genus: new_genus }
        let(:taxon) { create :species, :obsolete_combination, genus: old_genus, current_taxon: valid_taxon }

        it "returns the parent of the valid name" do
          expect(described_class[taxon][:current_valid_parent]).to eq new_genus.name_cache
        end
      end

      context 'when taxon is a junior synonym in another genus' do
        let(:valid_taxon) { create :species, genus: genus }
        let(:taxon) { create :species, :synonym, genus: create(:genus), current_taxon: valid_taxon }

        it "returns the parent of the valid name" do
          expect(described_class[taxon][:current_valid_parent]).to eq genus.name_cache
        end
      end
    end

    describe "[25]: `status act html`" do
      let(:taxon) { create :species }

      it "is the phrase of `StatusAct`" do
        result = Exporters::Antweb::StatusAct::Result.new('Synonym of Y in X, 2011: 40', nil)
        allow(Exporters::Antweb::StatusAct).to receive(:[]).with(taxon).and_return result

        expect(described_class[taxon][:status_act_html]).to eq 'Synonym of Y in X, 2011: 40'
      end
    end

    describe "[24]: `homonym replaced by`" do
      context "when taxon is not a homonym" do
        let(:taxon) { create :species }

        specify { expect(described_class[taxon][:homonym_replaced_by]).to eq nil }
      end

      context "when taxon is a junior homonym" do
        let(:replacement) { create :species }
        let(:taxon) { create :species, :homonym, homonym_replaced_by: replacement }

        it "gives the subfamily and valid name of the replacement" do
          expect(described_class[taxon][:homonym_replaced_by]).
            to eq "#{Exporters::Antweb::TaxonomicAttributes[replacement][:subfamily]} #{replacement.name.name}"
        end
      end

      context "when the replacement name is itself now a junior synonym" do
        let(:valid_taxon) { create :species }
        let(:replacement) { create :species, :synonym, current_taxon: valid_taxon }
        let(:taxon) { create :species, :homonym, homonym_replaced_by: replacement }

        it "follows it to the valid name" do
          expect(described_class[taxon][:homonym_replaced_by]).
            to eq "#{Exporters::Antweb::TaxonomicAttributes[valid_taxon][:subfamily]} #{valid_taxon.name.name}"
        end
      end

      context "when the replacement name now belongs to an infrasubspecies" do
        let(:infrasubspecies) { create :infrasubspecies, :unavailable }
        let(:replacement) { create :subspecies, :obsolete_combination, current_taxon: infrasubspecies }
        let(:taxon) { create :species, :homonym, homonym_replaced_by: replacement }

        it "exports it with the subfamily of its genus (one bad row would stop the whole export)" do
          expect(described_class[taxon][:homonym_replaced_by]).
            to eq "#{Exporters::Antweb::TaxonomicAttributes[infrasubspecies.genus][:subfamily]} " \
                  "#{infrasubspecies.name.name}"
        end
      end
    end
  end
end
