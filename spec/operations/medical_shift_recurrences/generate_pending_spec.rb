# frozen_string_literal: true

require "rails_helper"

RSpec.describe MedicalShiftRecurrences::GeneratePending, type: :operation do
  describe ".result" do
    let(:user) { create(:user) }

    context "with recurrences that need generation" do
      let!(:recurrence_without_generation) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "weekly",
          day_of_week: 1,
          start_date: Time.zone.tomorrow,
          last_generated_until: nil
        )
      end

      let!(:recurrence_with_old_generation) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "weekly",
          day_of_week: 3,
          start_date: Time.zone.tomorrow,
          last_generated_until: 1.month.from_now.to_date
        )
      end

      let!(:up_to_date_recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "weekly",
          day_of_week: 5,
          start_date: Time.zone.tomorrow,
          last_generated_until: 6.months.from_now.to_date
        )
      end

      let!(:deleted_recurrence) do
        create(
          :medical_shift_recurrence, :deleted,
          user: user,
          frequency: "weekly",
          day_of_week: 2,
          start_date: Time.zone.tomorrow,
          last_generated_until: nil
        )
      end

      it "is successful" do
        result = described_class.result

        expect(result.success?).to be true
      end

      it "processes recurrences that need generation" do
        result = described_class.result

        expect(result.processed).to eq(2)
      end

      it "generates shifts for recurrences without generation" do
        _result = described_class.result

        expect(recurrence_without_generation.reload.medical_shifts.count).to be > 0
      end

      it "generates additional shifts for recurrences with old generation" do
        initial_count = recurrence_with_old_generation.medical_shifts.count

        _result = described_class.result

        expect(recurrence_with_old_generation.reload.medical_shifts.count).to be > initial_count
      end

      it "does not process up-to-date recurrences" do
        _result = described_class.result

        expect(up_to_date_recurrence.reload.last_generated_until)
          .to eq(6.months.from_now.to_date)
      end

      it "does not process deleted recurrences" do
        _result = described_class.result

        expect(deleted_recurrence.reload.medical_shifts.count).to eq(0)
      end

      it "returns the total number of shifts created" do
        result = described_class.result

        expect(result.shifts_created).to be > 0
      end

      it "updates last_generated_until for processed recurrences" do
        target_date = 4.months.from_now.to_date

        _result = described_class.result(target_date: target_date)

        expect(recurrence_without_generation.reload.last_generated_until).to eq(target_date)
        expect(recurrence_with_old_generation.reload.last_generated_until).to eq(target_date)
      end

      it "copies the recurrence color to the generated shifts" do
        recurrence_without_generation.update!(color: "#ff5733")

        _result = described_class.result

        expect(recurrence_without_generation.reload.medical_shifts.pluck(:color).uniq).to eq(["#ff5733"])
      end

      it "generates shifts only on the recurrence day_of_week" do
        _result = described_class.result

        expect(recurrence_with_old_generation.reload.medical_shifts.map { |shift| shift.start_date.wday }.uniq)
          .to eq([3])
      end

      it "returns empty errors array when all succeed" do
        result = described_class.result

        expect(result.errors).to be_empty
      end
    end

    context "with custom target_date" do
      let!(:recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "weekly",
          day_of_week: 1,
          start_date: Time.zone.tomorrow,
          last_generated_until: nil
        )
      end

      it "generates shifts until the specified target_date" do
        target_date = 2.months.from_now.to_date

        _result = described_class.result(target_date: target_date)

        expect(recurrence.reload.last_generated_until).to eq(target_date)
      end
    end

    context "when errors occur during generation" do
      let!(:recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "weekly",
          day_of_week: 1,
          start_date: Time.zone.tomorrow,
          last_generated_until: nil
        )
      end

      before do
        allow(MedicalShifts::Create).to receive(:result)
          .and_raise(StandardError.new("Database connection failed"))
      end

      it "is still successful" do
        result = described_class.result

        expect(result.success?).to be true
      end

      it "captures errors" do
        result = described_class.result

        expect(result.errors).not_to be_empty
        expect(result.errors.first[:recurrence_id]).to eq(recurrence.id)
        expect(result.errors.first[:error]).to include("Database connection failed")
      end
    end

    context "when a shift cannot be created" do
      let!(:recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "weekly",
          day_of_week: 4,
          start_date: Date.new(2026, 9, 1),
          last_generated_until: nil
        )
      end

      # Makes the 09-17 shift fail the model's color validation.
      before do
        allow(MedicalShifts::Create).to receive(:result).and_wrap_original do |original, attributes:, user_id:|
          attributes = attributes.merge(color: "invalid") if attributes[:start_date] == Date.new(2026, 9, 17)
          original.call(attributes:, user_id:)
        end
      end

      it "reports the failed date in errors and still counts the recurrence as processed" do
        result = described_class.result(target_date: Date.new(2026, 9, 30))

        expect(result.errors).to eq([{ recurrence_id: recurrence.id, error: "Failed to create shift for 2026-09-17" }])
        expect(result.processed).to eq(1)
        expect(result.shifts_created).to eq(2)
      end

      it "leaves last_generated_until on the day before the failed date" do
        _result = described_class.result(target_date: Date.new(2026, 9, 30))

        expect(recurrence.reload.last_generated_until).to eq(Date.new(2026, 9, 16))
      end
    end

    context "with no recurrences needing generation" do
      it "is successful" do
        result = described_class.result

        expect(result.success?).to be true
      end

      it "processes zero recurrences" do
        result = described_class.result

        expect(result.processed).to eq(0)
      end

      it "creates zero shifts" do
        result = described_class.result

        expect(result.shifts_created).to eq(0)
      end

      it "has no errors" do
        result = described_class.result

        expect(result.errors).to be_empty
      end
    end

    context "with recurrence ending before target_date" do
      let!(:recurrence_with_end_date) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "weekly",
          day_of_week: 1,
          start_date: Time.zone.tomorrow,
          end_date: 1.month.from_now.to_date,
          last_generated_until: nil
        )
      end

      it "does not generate shifts beyond end_date" do
        _result = described_class.result(target_date: 6.months.from_now.to_date)

        recurrence_with_end_date.reload.medical_shifts.each do |shift|
          expect(shift.start_date).to be <= recurrence_with_end_date.end_date
        end
      end
    end
  end
end
