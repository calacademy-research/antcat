# frozen_string_literal: true

require 'rails_helper'

describe HistoryItem, :relational_hi do
  it { is_expected.to be_versioned }

  describe 'relations' do
    it { is_expected.to belong_to(:protonym).required }
  end

  describe 'validations' do
    it { is_expected.to validate_inclusion_of(:type).in_array(described_class::TYPES) }

    it do
      is_expected.to validate_inclusion_of(:rank).
        in_array(Rank::AntCatSpecific::TYPE_SPECIFIC_HISTORY_ITEM_TYPES).allow_nil
    end

    describe '#object_protonym_id validations' do
      let(:history_item) { build_stubbed :history_item, :junior_synonym_of }

      it 'cannot refer to its own protonym in `object_protonym_id`' do
        expect { history_item.object_protonym = history_item.protonym }.to change { history_item.valid? }.to(false)

        expect(history_item.errors.where(:object_protonym).map(&:message)).
          to include("cannot be the same as the history item's protonym")
      end
    end

    describe '#pages validations' do
      subject(:history_item) { build_stubbed :history_item, :junior_synonym_of }

      let(:format_error_message) { "cannot contain: ; < > { }" }

      it { is_expected.to validate_length_of(:pages).is_at_most(described_class::PAGES_MAX_LENGTH) }

      it { is_expected.to allow_value('1').for :pages }
      it { is_expected.to allow_value('1, 2-3').for :pages }
      it { is_expected.to allow_value('1 (in text)').for :pages }

      it { is_expected.not_to allow_value('1; 2').for(:pages).with_message(format_error_message) }
      it { is_expected.not_to allow_value(Taxt.ref(1)).for(:pages).with_message(format_error_message) }
      it { is_expected.not_to allow_value('<').for(:pages).with_message(format_error_message) }
    end

    describe '#validate_optional_reference_and_pages' do
      context 'with relational history item' do
        context 'when `reference` and `pages` are optional for item type' do
          let(:history_item) { build_stubbed :history_item, :unavailable_name }

          it 'must have both `reference` and `pages`, or neither' do
            expect { history_item.pages = '5' }.to change { history_item.valid? }.to(false)

            expect(history_item.errors.where(:base).map(&:message)).
              to include("Reference and pages can't be blank if one of them is not")
          end
        end
      end
    end

    describe '#text_value validations' do
      subject(:history_item) { build_stubbed :history_item, :form_descriptions }

      let(:format_error_message) { "cannot contain: ; { }" }

      it { is_expected.to validate_length_of(:text_value).is_at_most(described_class::TEXT_VALUE_MAX_LENGTH) }

      it { is_expected.to allow_value('w.').for :text_value }
      it { is_expected.to allow_value('abc q, w.').for :text_value }
      it { is_expected.to allow_value('w. (abc)').for :text_value }

      it { is_expected.not_to allow_value('w.; q.').for(:text_value).with_message(format_error_message) }
      it { is_expected.not_to allow_value(Taxt.ref(1)).for(:text_value).with_message(format_error_message) }
    end
  end

  describe 'type-related validations' do
    context 'when `type` is `TAXT`' do
      subject { build_stubbed :history_item, :taxt }

      it do
        is_expected.to validate_presence_of :taxt
        is_expected.to validate_absence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_absence_of :text_value

        is_expected.to validate_absence_of :reference
        is_expected.to validate_absence_of :pages
        is_expected.to validate_absence_of :object_protonym
        is_expected.to validate_absence_of :object_taxon
      end
    end

    context 'when `type` is `TYPE_SPECIMEN_DESIGNATION`' do
      subject { build_stubbed :history_item, :type_specimen_designation }

      it do
        is_expected.to validate_absence_of :taxt
        is_expected.to validate_presence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_absence_of :text_value

        is_expected.to validate_presence_of :reference
        is_expected.to validate_presence_of :pages
        is_expected.to validate_absence_of :object_protonym
        is_expected.to validate_absence_of :object_taxon
      end

      it do
        is_expected.to validate_inclusion_of(:subtype).
          in_array(History::Definitions::TYPE_SPECIMEN_DESIGNATION_SUBTYPES)
      end
    end

    context 'when `type` is `FORM_DESCRIPTIONS`' do
      subject { build_stubbed :history_item, :form_descriptions }

      it do
        is_expected.to validate_absence_of :taxt
        is_expected.to validate_absence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_presence_of :text_value

        is_expected.to validate_presence_of :reference
        is_expected.to validate_presence_of :pages
        is_expected.to validate_absence_of :object_protonym
        is_expected.to validate_absence_of :object_taxon
      end
    end

    context 'when `type` is `COMBINATION_IN`' do
      subject { build_stubbed :history_item, :combination_in }

      it do
        is_expected.to validate_absence_of :taxt
        is_expected.to validate_absence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_absence_of :text_value

        is_expected.to validate_presence_of :reference
        is_expected.to validate_presence_of :pages
        is_expected.to validate_absence_of :object_protonym
        is_expected.to validate_presence_of :object_taxon
      end
    end

    context 'when `type` is `JUNIOR_SYNONYM_OF`' do
      subject { build_stubbed :history_item, :junior_synonym_of }

      it do
        is_expected.to validate_absence_of :taxt
        is_expected.to validate_absence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_absence_of :text_value

        is_expected.to validate_presence_of :reference
        is_expected.to validate_presence_of :pages
        is_expected.to validate_presence_of :object_protonym
        is_expected.to validate_absence_of :object_taxon
      end
    end

    context 'when `type` is `SENIOR_SYNONYM_OF`' do
      subject { build_stubbed :history_item, :senior_synonym_of }

      it do
        is_expected.to validate_absence_of :taxt
        is_expected.to validate_absence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_absence_of :text_value

        is_expected.to validate_presence_of :reference
        is_expected.to validate_presence_of :pages
        is_expected.to validate_presence_of :object_protonym
        is_expected.to validate_absence_of :object_taxon
      end
    end

    context 'when `type` is `STATUS_AS_SPECIES`' do
      subject { build_stubbed :history_item, :status_as_species }

      it do
        is_expected.to validate_absence_of :taxt
        is_expected.to validate_absence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_absence_of :text_value

        is_expected.to validate_presence_of :reference
        is_expected.to validate_presence_of :pages
        is_expected.to validate_absence_of :object_protonym
        is_expected.to validate_absence_of :object_taxon
      end
    end

    context 'when `type` is `UNAVAILABLE_INFRASUBSPECIFIC_NAME`' do
      subject { build_stubbed :history_item, :unavailable_infrasubspecific_name }

      it do
        is_expected.to validate_absence_of :taxt
        is_expected.to validate_absence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_absence_of :text_value

        is_expected.to validate_presence_of :reference
        is_expected.to validate_presence_of :pages
        is_expected.to validate_absence_of :object_protonym
        is_expected.to validate_absence_of :object_taxon
      end
    end

    context 'when `type` is `DECLARED_UNAVAILABLE_INFRASUBSPECIFIC_NAME`' do
      subject { build_stubbed :history_item, :declared_unavailable_infrasubspecific_name }

      it do
        is_expected.to validate_absence_of :taxt
        is_expected.to validate_absence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_absence_of :text_value

        is_expected.to validate_presence_of :reference
        is_expected.to validate_presence_of :pages
        is_expected.to validate_absence_of :object_protonym
        is_expected.to validate_absence_of :object_taxon
      end
    end

    context 'when `type` is `SUBSPECIES_OF`' do
      subject { build_stubbed :history_item, :subspecies_of }

      it do
        is_expected.to validate_absence_of :taxt
        is_expected.to validate_absence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_absence_of :text_value

        is_expected.to validate_presence_of :reference
        is_expected.to validate_presence_of :pages
        is_expected.to validate_presence_of :object_protonym
        is_expected.to validate_absence_of :object_taxon
      end
    end

    context 'when `type` is `JUNIOR_PRIMARY_HOMONYM_OF`' do
      subject { build_stubbed :history_item, :junior_primary_homonym_of }

      it do
        is_expected.to validate_absence_of :taxt
        is_expected.to validate_absence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_absence_of :text_value

        is_expected.to validate_absence_of :object_protonym
        is_expected.to validate_presence_of :object_taxon
      end
    end

    context 'when `type` is `JUNIOR_PRIMARY_HOMONYM_OF_HARDCODED_GENUS`' do
      subject { build_stubbed :history_item, :junior_primary_homonym_of_hardcoded_genus }

      it do
        is_expected.to validate_absence_of :taxt
        is_expected.to validate_absence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_presence_of :text_value

        is_expected.to validate_absence_of :object_protonym
        is_expected.to validate_absence_of :object_taxon
      end
    end

    context 'when `type` is `JUNIOR_SECONDARY_HOMONYM_OF`' do
      subject { build_stubbed :history_item, :junior_secondary_homonym_of }

      it do
        is_expected.to validate_absence_of :taxt
        is_expected.to validate_absence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_absence_of :text_value

        is_expected.to validate_absence_of :object_protonym
        is_expected.to validate_presence_of :object_taxon
      end
    end

    context 'when `type` is `HOMONYM_REPLACED_BY`' do
      subject { build_stubbed :history_item, :homonym_replaced_by }

      it do
        is_expected.to validate_absence_of :taxt
        is_expected.to validate_absence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_absence_of :text_value

        is_expected.to validate_absence_of :object_protonym
        is_expected.to validate_presence_of :object_taxon
      end
    end

    context 'when `type` is `REPLACEMENT_NAME_FOR`' do
      subject { build_stubbed :history_item, :replacement_name_for }

      it do
        is_expected.to validate_absence_of :taxt
        is_expected.to validate_absence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_absence_of :text_value

        is_expected.to validate_absence_of :object_protonym
        is_expected.to validate_presence_of :object_taxon
      end
    end

    context 'when `type` is `UNAVAILABLE_NAME`' do
      subject { build_stubbed :history_item, :unavailable_name }

      it do
        is_expected.to validate_absence_of :taxt
        is_expected.to validate_absence_of :subtype
        is_expected.to validate_absence_of :picked_value
        is_expected.to validate_absence_of :text_value

        is_expected.to validate_absence_of :object_protonym
        is_expected.to validate_absence_of :object_taxon
      end
    end
  end

  describe 'callbacks' do
    it { is_expected.to strip_attributes(:taxt, :rank, :subtype, :picked_value, :text_value, :pages) }

    it_behaves_like "a taxt column with cleanup", :taxt do
      subject { build :history_item }
    end
  end

  describe '#standard_format?' do
    context 'with `TAXT` item' do
      context 'with standard format' do
        let(:history_item) { create :history_item, :taxt, taxt: "Lectotype designation: #{Taxt.ref(1)}: 23" }

        specify { expect(history_item.standard_format?).to eq true }
      end

      context 'with non-standard format' do
        let(:history_item) { create :history_item, :taxt, taxt: "Pizza designation: #{Taxt.ref(1)}: 23" }

        specify { expect(history_item.standard_format?).to eq false }
      end
    end

    context 'with relational item' do
      let(:history_item) { create :history_item, :form_descriptions }

      specify { expect(history_item.standard_format?).to eq true }
    end
  end

  describe '#to_taxt' do
    context 'when `type` is `TYPE_SPECIMEN_DESIGNATION`' do
      context 'when `subtype` is `LECTOTYPE_DESIGNATION`' do
        let(:history_item) { create :history_item, :lectotype_designation }

        specify do
          expect(history_item.to_taxt).
            to eq "Lectotype designation: #{history_item.citation_taxt}."
        end
      end

      context 'when `subtype` is `NEOTYPE_DESIGNATION`' do
        let(:history_item) { create :history_item, :neotype_designation }

        specify do
          expect(history_item.to_taxt).
            to eq "Neotype designation: #{history_item.citation_taxt}."
        end
      end
    end

    context 'when `type` is `FORM_DESCRIPTIONS`' do
      let(:history_item) { create :history_item, :form_descriptions, text_value: 'q.' }

      specify do
        expect(history_item.to_taxt).to eq "#{history_item.citation_taxt} (q.)."
      end
    end

    context 'when `type` is `COMBINATION_IN`' do
      context 'without `force_author_citation`' do
        let(:history_item) { create :history_item, :combination_in }

        specify do
          expect(history_item.to_taxt).
            to eq "Combination in #{Taxt.tax(history_item.object_taxon.id)}: #{history_item.citation_taxt}."
        end
      end

      context 'with `force_author_citation`' do
        let(:history_item) { create :history_item, :combination_in, :force_author_citation }

        specify do
          expect(history_item.to_taxt).
            to eq "Combination in #{Taxt.taxac(history_item.object_taxon.id)}: #{history_item.citation_taxt}."
        end
      end
    end

    context 'when `type` is `JUNIOR_SYNONYM_OF`' do
      context 'without `force_author_citation`' do
        let(:history_item) { create :history_item, :junior_synonym_of }

        specify do
          expect(history_item.to_taxt).
            to eq "Junior synonym of #{Taxt.prott(history_item.object_protonym.id)}: #{history_item.citation_taxt}."
        end
      end

      context 'with `force_author_citation`' do
        let(:history_item) { create :history_item, :junior_synonym_of, :force_author_citation }

        specify do
          expect(history_item.to_taxt).
            to eq "Junior synonym of #{Taxt.prottac(history_item.object_protonym.id)}: #{history_item.citation_taxt}."
        end
      end

      context 'with `object` template' do
        let(:history_item) { create :history_item, :junior_synonym_of }

        specify do
          expect(history_item.to_taxt(:object)).
            to eq "Senior synonym of #{Taxt.prott(history_item.protonym.id)}: #{history_item.citation_taxt}."
        end
      end
    end

    context 'when `type` is `SENIOR_SYNONYM_OF`' do
      context 'without `force_author_citation`' do
        let(:history_item) { create :history_item, :senior_synonym_of }

        specify do
          expect(history_item.to_taxt).
            to eq "Senior synonym of #{Taxt.prott(history_item.object_protonym.id)}: #{history_item.citation_taxt}."
        end
      end

      context 'with `force_author_citation`' do
        let(:history_item) { create :history_item, :senior_synonym_of, :force_author_citation }

        specify do
          expect(history_item.to_taxt).
            to eq "Senior synonym of #{Taxt.prottac(history_item.object_protonym.id)}: #{history_item.citation_taxt}."
        end
      end
    end

    context 'when `type` is `STATUS_AS_SPECIES`' do
      let(:history_item) { create :history_item, :status_as_species }

      specify do
        expect(history_item.to_taxt).to eq "Status as species: #{history_item.citation_taxt}."
      end
    end

    context 'when `type` is `FIRST_AVAILABLE_USE_UNAVAILABLE_INFRASUBSPECIFIC`' do
      context 'without a citation' do
        let(:history_item) { create :history_item, :first_available_use_unavailable_infrasubspecific }

        specify do
          expect(history_item.to_taxt).to eq "[First available use of #{Taxt.taxac(history_item.object_taxon.id)}; " \
                                             "unavailable (infrasubspecific) name.]"
        end
      end

      context 'with a citation' do
        let(:history_item) { create :history_item, :first_available_use_unavailable_infrasubspecific, :with_reference }

        specify do
          expect(history_item.to_taxt).to eq "[First available use of #{Taxt.taxac(history_item.object_taxon.id)}; " \
                                             "unavailable (infrasubspecific) name (#{history_item.citation_taxt}).]"
        end
      end
    end

    context 'when `type` is `ALSO_DESCRIBED_AS_NEW`' do
      let(:history_item) { create :history_item, :also_described_as_new }

      specify { expect(history_item.to_taxt).to eq "[Also described as new by #{history_item.citation_taxt}.]" }
    end

    context 'when `type` is `MISSPELLED_AS`' do
      let(:history_item) { create :history_item, :misspelled_as }

      specify do
        expect(history_item.to_taxt).
          to eq "[Misspelled as {misspelling <i>atrata</i>} by #{history_item.citation_taxt}.]"
      end
    end

    context 'when `type` is `MISSPELLED_AS` and the spelling was typed without italics' do
      context 'with a species-group protonym' do
        let(:history_item) do
          create :history_item, :misspelled_as, text_value: '4spinosus', protonym: create(:protonym, :species_group)
        end

        it 'stores and prints the spelling in italics' do
          expect(history_item.text_value).to eq '<i>4spinosus</i>'
          expect(history_item.to_taxt).
            to eq "[Misspelled as {misspelling <i>4spinosus</i>} by #{history_item.citation_taxt}.]"
        end
      end

      context 'with a genus-group protonym' do
        let(:history_item) do
          create :history_item, :misspelled_as, text_value: 'Dorilus', protonym: create(:protonym, :genus_group)
        end

        specify { expect(history_item.text_value).to eq '<i>Dorilus</i>' }
      end

      context 'with spaces around the spelling' do
        let(:history_item) do
          create :history_item, :misspelled_as, text_value: ' Dorilus ', protonym: create(:protonym, :genus_group)
        end

        specify { expect(history_item.text_value).to eq '<i>Dorilus</i>' }
      end

      context 'with a family-group protonym' do
        let(:history_item) do
          create :history_item, :misspelled_as, text_value: 'Dorilinae', protonym: create(:protonym, :family_group)
        end

        it 'keeps it roman' do
          expect(history_item.text_value).to eq 'Dorilinae'
        end
      end
    end

    context 'when `type` is `EMENDATION`' do
      context 'with subtype `Justified`' do
        let(:history_item) { create :history_item, :emendation }

        specify do
          expect(history_item.to_taxt).
            to eq "[Justified emendation of spelling to <i>binghamii</i> by #{history_item.citation_taxt}.]"
        end
      end

      context 'with subtype `DeemedJustified`' do
        let(:history_item) { create :history_item, :emendation, subtype: History::Definitions::EMENDATION_DEEMED_JUSTIFIED }

        specify do
          expect(history_item.to_taxt).to eq "[Emendation of spelling to <i>binghamii</i>, unjustified but in prevailing " \
                                             "usage and deemed justified (Art. 33.2.3.1) by #{history_item.citation_taxt}.]"
        end
      end

      context 'with subtype `Unjustified`' do
        let(:history_item) { create :history_item, :unjustified_emendation }

        specify do
          expect(history_item.to_taxt).to eq "[Unjustified emendation of spelling to " \
                                             "#{Taxt.tax(history_item.object_taxon.id)} by #{history_item.citation_taxt}.]"
        end
      end

      it 'requires a known subtype and the emended spelling' do
        expect(build(:history_item, :emendation, subtype: 'Other')).not_to be_valid
        expect(build(:history_item, :emendation, text_value: nil)).not_to be_valid
      end

      it "requires the unjustified emendation's own record, with that status, and only for that kind" do
        item = build :history_item, :emendation, subtype: History::Definitions::EMENDATION_UNJUSTIFIED
        expect(item).not_to be_valid
        expect(item.errors.where(:object_taxon).map(&:message)).
          to include("must be set to the unjustified emendation's own record")

        item.object_taxon = create :family
        expect(item).not_to be_valid
        expect(item.errors.where(:object_taxon).map(&:message)).
          to include("must have the status 'unjustified emendation'")

        justified = build :history_item, :emendation, object_taxon: create(:family)
        expect(justified).not_to be_valid
        expect(justified.errors.where(:object_taxon).map(&:message)).to include('is only for an unjustified emendation')

        expect(create(:history_item, :unjustified_emendation)).to be_valid
      end

      it 'requires an emendation of this name, with the spelling of its record' do
        item = create :history_item, :unjustified_emendation
        item.object_taxon = create :genus, :unjustified_emendation, current_taxon: create(:genus)
        item.text_value = item.object_taxon.name.epithet
        expect(item).not_to be_valid
        expect(item.errors.where(:object_taxon).map(&:message)).
          to include('must be an unjustified emendation of this name (its current taxon has another protonym)')

        item = create :history_item, :unjustified_emendation
        epithet = item.object_taxon.name.epithet
        item.text_value = '<i>otherspelling</i>'
        expect(item).not_to be_valid
        expect(item.errors.where(:text_value).map(&:message)).
          to include("must be the spelling of the linked record (#{epithet})")

        item.text_value = epithet
        expect(item).to be_valid
      end
    end

    context 'when `type` is `INCERTAE_SEDIS_IN`' do
      History::Definitions::INCERTAE_SEDIS_IN_PREFIXES.each do |subtype, prefix|
        context "with subtype `#{subtype}`" do
          let(:history_item) { create :history_item, :incertae_sedis_in, subtype: subtype }

          specify do
            expect(history_item.to_taxt).
              to eq "#{prefix} in #{Taxt.tax(history_item.object_taxon.id)}: #{history_item.citation_taxt}."
          end
        end
      end

      it 'requires a known subtype' do
        expect(build(:history_item, :incertae_sedis_in, subtype: 'Other')).not_to be_valid
      end
    end

    context 'when `type` is `MATERIAL_REFERRED_TO`' do
      let(:history_item) { create :history_item, :material_referred_to }

      specify do
        expect(history_item.to_taxt).
          to eq "Material referred to #{Taxt.tax(history_item.object_taxon.id)} by #{history_item.citation_taxt}."
      end
    end

    context 'when `type` is `MATERIAL_OF_UNAVAILABLE_NAME_REFERRED_HERE`' do
      let(:history_item) { create :history_item, :material_of_unavailable_name_referred_here }

      specify do
        expect(history_item.to_taxt).to eq "Material of the unavailable name #{Taxt.tax(history_item.object_taxon.id)} " \
                                           "referred here by #{history_item.citation_taxt}."
      end
    end

    context 'when `type` is `UNAVAILABLE_INFRASUBSPECIFIC_NAME`' do
      let(:history_item) { create :history_item, :unavailable_infrasubspecific_name }

      specify do
        expect(history_item.to_taxt).
          to eq "As unavailable (infrasubspecific) name: #{history_item.citation_taxt}."
      end
    end

    context 'when `type` is `DECLARED_UNAVAILABLE_INFRASUBSPECIFIC_NAME`' do
      let(:history_item) { create :history_item, :declared_unavailable_infrasubspecific_name }

      specify do
        expect(history_item.to_taxt).
          to eq "Declared as unavailable (infrasubspecific) name: #{history_item.citation_taxt}."
      end
    end

    context 'when `type` is `SUBSPECIES_OF`' do
      context 'without `force_author_citation`' do
        let(:history_item) { create :history_item, :subspecies_of }

        specify do
          expect(history_item.to_taxt).
            to eq "Subspecies of #{Taxt.prott(history_item.object_protonym.id)}: #{history_item.citation_taxt}."
        end
      end

      context 'with `force_author_citation`' do
        let(:history_item) { create :history_item, :subspecies_of, :force_author_citation }

        specify do
          expect(history_item.to_taxt).
            to eq "Subspecies of #{Taxt.prottac(history_item.object_protonym.id)}: #{history_item.citation_taxt}."
        end
      end
    end

    context 'when `type` is `JUNIOR_PRIMARY_HOMONYM_OF`' do
      context 'without reference' do
        let(:history_item) { create :history_item, :junior_primary_homonym_of }

        specify do
          expect(history_item.to_taxt).
            to eq "[Junior primary homonym of #{Taxt.taxac(history_item.object_taxon.id)}.]"
        end
      end

      context 'with reference' do
        let(:history_item) { create :history_item, :junior_primary_homonym_of, :with_reference }

        specify do
          expect(history_item.to_taxt).
            to eq "[Junior primary homonym of #{Taxt.taxac(history_item.object_taxon.id)} (#{history_item.citation_taxt}).]"
        end
      end
    end

    context 'when `type` is `JUNIOR_PRIMARY_HOMONYM_OF_HARDCODED_GENUS`' do
      context 'without reference' do
        let(:history_item) { create :history_item, :junior_primary_homonym_of_hardcoded_genus }

        specify do
          expect(history_item.to_taxt).
            to eq "[Junior primary homonym of {#{Taxt::UNMISSING_TAG} #{history_item.text_value}}.]"
        end
      end

      context 'with reference' do
        let(:history_item) { create :history_item, :junior_primary_homonym_of_hardcoded_genus, :with_reference }

        specify do
          expect(history_item.to_taxt).to eq "[Junior primary homonym of " \
          "{#{Taxt::UNMISSING_TAG} #{history_item.text_value}} [#{history_item.citation_taxt}].]"
        end
      end
    end

    context 'when `type` is `JUNIOR_SECONDARY_HOMONYM_OF`' do
      context 'without reference' do
        let(:history_item) { create :history_item, :junior_secondary_homonym_of }

        specify do
          expect(history_item.to_taxt).
            to eq "[Junior secondary homonym of #{Taxt.taxac(history_item.object_taxon.id)}.]"
        end
      end

      context 'with reference' do
        let(:history_item) { create :history_item, :junior_secondary_homonym_of, :with_reference }

        specify do
          expect(history_item.to_taxt).
            to eq "[Junior secondary homonym of #{Taxt.taxac(history_item.object_taxon.id)} (#{history_item.citation_taxt}).]"
        end
      end
    end

    context 'when `type` is `HOMONYM_REPLACED_BY`' do
      context 'without reference' do
        let(:history_item) { create :history_item, :homonym_replaced_by }

        specify do
          expect(history_item.to_taxt).
            to eq "Replacement name: #{Taxt.taxac(history_item.object_taxon.id)}."
        end
      end

      context 'with reference' do
        let(:history_item) { create :history_item, :homonym_replaced_by, :with_reference }

        specify do
          expect(history_item.to_taxt).
            to eq "Replacement name: #{Taxt.taxac(history_item.object_taxon.id)} (#{history_item.citation_taxt})."
        end
      end
    end

    context 'when `type` is `REPLACEMENT_NAME_FOR`' do
      context 'without reference' do
        let(:history_item) { create :history_item, :replacement_name_for }

        specify do
          expect(history_item.to_taxt).
            to eq "Replacement name for #{Taxt.taxac(history_item.object_taxon.id)}."
        end
      end

      context 'with reference' do
        let(:history_item) { create :history_item, :replacement_name_for, :with_reference }

        specify do
          expect(history_item.to_taxt).
            to eq "Replacement name for #{Taxt.taxac(history_item.object_taxon.id)} (#{history_item.citation_taxt})."
        end
      end

      context "when `object_taxon`'s protonym have 'junior homonym of' history items" do
        let!(:object_taxon) { create :species }
        let!(:trailer_1) { create :history_item, :junior_primary_homonym_of, protonym: object_taxon.protonym }
        let!(:trailer_2) { create :history_item, :junior_secondary_homonym_of, protonym: object_taxon.protonym }
        let(:history_item) { create :history_item, :replacement_name_for, object_taxon: object_taxon }

        it 'renders them as "trailers"' do
          expect(history_item.to_taxt).
            to eq "Replacement name for #{Taxt.taxac(history_item.object_taxon.id)}. #{trailer_1.to_taxt}; #{trailer_2.to_taxt}"
        end
      end

      context "when `object_taxon`'s protonym have hardcoded 'junior homonym of' history items" do
        let!(:object_taxon) { create :species }
        let!(:trailer_1) { create :history_item, :junior_primary_homonym_of_hardcoded_genus, protonym: object_taxon.protonym }

        let(:history_item) { create :history_item, :replacement_name_for, object_taxon: object_taxon }

        it 'renders them as "trailers"' do
          expect(history_item.to_taxt).
            to eq "Replacement name for #{Taxt.taxac(history_item.object_taxon.id)}. #{trailer_1.to_taxt}"
        end
      end
    end

    context 'when `type` is `UNAVAILABLE_NAME`' do
      context 'without reference' do
        let(:history_item) { create :history_item, :unavailable_name }

        specify do
          expect(history_item.to_taxt).to eq "Unavailable name."
        end
      end

      context 'with reference' do
        let(:history_item) { create :history_item, :unavailable_name, :with_reference }

        specify do
          expect(history_item.to_taxt).to eq "Unavailable name (#{history_item.citation_taxt})."
        end
      end
    end
  end

  describe '#citation_taxt' do
    context 'with `TAXT` item' do
      let(:history_item) { create :history_item, taxt: "Lectotype designation: #{Taxt.ref(1)}: 23" }

      specify { expect { history_item.citation_taxt }.to raise_error('not supported') }
    end

    context 'with relational item' do
      context 'when item supports citations (`reference` + `pages`)' do
        let(:history_item) { create :history_item, :form_descriptions }

        specify do
          expect(history_item.citation_taxt).
            to eq "#{Taxt.ref(history_item.reference.id)}: #{history_item.pages}"
        end
      end

      context 'when item does not support citations' do
        # For future item types.
      end
    end
  end

  describe '#ids_from_taxon_tags' do
    context 'when taxt contains no tax or taxac tags' do
      let!(:history_item) { create :history_item, :taxt, taxt: 'pizza festival' }

      specify { expect(history_item.ids_from_taxon_tags).to eq [] }
    end

    context 'when taxt contains tax or taxac tags' do
      let(:taxon_1) { create :any_taxon }
      let(:taxon_2) { create :any_taxon }
      let!(:history_item) { create :history_item, :taxt, taxt: "#{Taxt.tax(taxon_1.id)}, #{Taxt.taxac(taxon_2.id)}" }

      it 'returns IDs of taxa referenced in tax and taxac tags' do
        expect(history_item.ids_from_taxon_tags).to match_array [taxon_1.id, taxon_2.id]
      end
    end
  end

  describe "unknown type" do
    it "is invalid instead of raising" do
      history_item = build :history_item, :taxt
      history_item.type = 'Bogus'

      expect { history_item.valid? }.not_to raise_error
      expect(history_item.errors[:type]).to be_present
    end
  end
end
