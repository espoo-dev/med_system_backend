# frozen_string_literal: true

require "rails_helper"

RSpec.describe MedicalShiftRecurrences::RecurrenceDateCalculatorService do
  let(:user) { create(:user) }

  describe "#dates_until" do
    let(:target_date) { 3.months.from_now.to_date }

    context "with deleted recurrence" do
      let(:recurrence) { create(:medical_shift_recurrence, :deleted, user: user) }

      it "returns empty array" do
        service = described_class.new(recurrence)
        result = service.dates_until(target_date)

        expect(result).to be_empty
      end
    end

    context "with weekly recurrence" do
      let(:start_date) { Date.current.next_occurring(:monday) }
      let(:recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "weekly",
          day_of_week: 1, # Monday
          start_date: start_date
        )
      end

      it "generates dates every week" do
        service = described_class.new(recurrence)
        dates = service.dates_until(2.months.from_now.to_date)

        expect(dates).to all(satisfy { |d| d.wday == 1 })
      end

      it "skips the start_date when it matches day_of_week" do
        service = described_class.new(recurrence)
        dates = service.dates_until(2.months.from_now.to_date)

        expect(dates.first).to eq(start_date + 7.days)
      end

      it "spaces dates 7 days apart" do
        service = described_class.new(recurrence)
        dates = service.dates_until(2.months.from_now.to_date)

        dates.each_cons(2) do |date1, date2|
          expect(date2 - date1).to eq(7)
        end
      end

      context "when start_date is not the target weekday" do
        let(:start_date) { Date.current.next_occurring(:wednesday) }

        it "first date is the next monday after start_date" do
          service = described_class.new(recurrence)
          dates = service.dates_until(2.months.from_now.to_date)

          expect(dates.first).to be > start_date
          expect(dates.first.wday).to eq(1)
        end
      end
    end

    context "with biweekly recurrence" do
      let(:start_date) { Date.current.next_occurring(:friday) }
      let(:recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "biweekly",
          day_of_week: 5, # Friday
          start_date: start_date
        )
      end

      it "generates dates every two weeks" do
        service = described_class.new(recurrence)
        dates = service.dates_until(3.months.from_now.to_date)

        dates.each_cons(2) do |date1, date2|
          expect(date2 - date1).to eq(14)
        end
      end

      it "skips the start_date and starts 14 days later" do
        service = described_class.new(recurrence)
        dates = service.dates_until(2.months.from_now.to_date)

        expect(dates.first).to eq(start_date + 14.days)
      end

      context "when start_date is not the target weekday" do
        let(:start_date) { Date.current.next_occurring(:monday) }

        it "first date is the next friday after start_date" do
          service = described_class.new(recurrence)
          dates = service.dates_until(2.months.from_now.to_date)

          expect(dates.first).to be > start_date
          expect(dates.first.wday).to eq(5)
        end
      end
    end

    context "with monthly_fixed_day recurrence" do
      let(:start_date) { Date.new(2026, 1, 15) }
      let(:recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "monthly_fixed_day",
          day_of_week: nil,
          day_of_month: 15,
          start_date: start_date
        )
      end

      it "generates dates on the same day each month" do
        service = described_class.new(recurrence)
        dates = service.dates_until(Date.new(2026, 6, 30))

        dates.each do |date|
          expect(date.day).to eq(15)
        end
      end

      it "skips the start_date when it matches day_of_month" do
        service = described_class.new(recurrence)
        dates = service.dates_until(Date.new(2026, 6, 30))

        expect(dates.first).to eq(Date.new(2026, 2, 15))
      end

      context "when day is 31" do
        let(:recurrence) do
          create(
            :medical_shift_recurrence,
            user: user,
            frequency: "monthly_fixed_day",
            day_of_week: nil,
            day_of_month: 31,
            start_date: Date.new(2026, 1, 31)
          )
        end

        it "skips months without day 31" do
          service = described_class.new(recurrence)
          dates = service.dates_until(Date.new(2026, 6, 30))

          months = dates.map(&:month)

          expect(months).to include(3, 5)
          expect(months).not_to include(2, 4, 6)
        end
      end

      context "when start_date day is before target day" do
        let(:start_date) { Date.new(2026, 1, 10) }

        it "first date is in the current month" do
          service = described_class.new(recurrence)
          dates = service.dates_until(Date.new(2026, 6, 30))

          expect(dates.first).to eq(Date.new(2026, 1, 15))
        end
      end

      context "when start_date day is after target day" do
        let(:start_date) { Date.new(2026, 1, 20) }

        it "first date is in the next month" do
          service = described_class.new(recurrence)
          dates = service.dates_until(Date.new(2026, 6, 30))

          expect(dates.first).to eq(Date.new(2026, 2, 15))
        end
      end
    end

    context "with end_date" do
      let(:recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "weekly",
          day_of_week: 3,
          start_date: Date.tomorrow,
          end_date: 1.month.from_now.to_date
        )
      end

      it "does not generate dates beyond end_date" do
        service = described_class.new(recurrence)
        dates = service.dates_until(6.months.from_now.to_date)

        expect(dates).to all(be <= recurrence.end_date)
      end

      it "respects end_date over target_date" do
        service = described_class.new(recurrence)
        dates = service.dates_until(6.months.from_now.to_date)

        expect(dates.last).to be <= 1.month.from_now.to_date
      end
    end

    context "with last_generated_until set" do
      let(:recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "weekly",
          day_of_week: 1,
          start_date: Date.current.next_occurring(:monday),
          last_generated_until: 1.month.from_now.to_date
        )
      end

      it "starts from the next occurrence after last_generated_until" do
        service = described_class.new(recurrence)
        dates = service.dates_until(3.months.from_now.to_date)

        expect(dates.first).to be > recurrence.last_generated_until
      end

      it "does not include dates before last_generated_until" do
        service = described_class.new(recurrence)
        dates = service.dates_until(3.months.from_now.to_date)

        expect(dates).to all(be > recurrence.last_generated_until)
      end

      it "keeps generating on the recurrence day_of_week" do
        service = described_class.new(recurrence)
        dates = service.dates_until(3.months.from_now.to_date)

        expect(dates).to all(satisfy { |date| date.wday == 1 })
      end
    end

    context "with last_generated_until misaligned with the weekly grid" do
      # Thursday recurrence whose last_generated_until landed on a Sunday,
      # as happened when it stored the generation horizon instead of the
      # last generated date.
      let(:recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "weekly",
          day_of_week: 4,
          start_date: Date.new(2026, 9, 1),
          last_generated_until: Date.new(2026, 11, 1)
        )
      end

      it "realigns to the recurrence day_of_week" do
        dates = described_class.new(recurrence).dates_until(Date.new(2027, 1, 31))

        expect(dates.first).to eq(Date.new(2026, 11, 5))
        expect(dates).to all(satisfy { |date| date.wday == 4 })
      end

      it "spaces dates 7 days apart" do
        dates = described_class.new(recurrence).dates_until(Date.new(2027, 1, 31))

        expect(dates.each_cons(2).map { |date1, date2| date2 - date1 }).to all(eq(7))
      end
    end

    context "with last_generated_until misaligned with the biweekly grid" do
      # First occurrence after start_date is Fri 2026-09-04, so the grid is
      # 09-04, 09-18, 10-02, 10-16, 10-30, 11-13...
      let(:recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "biweekly",
          day_of_week: 5,
          start_date: Date.new(2026, 9, 1),
          last_generated_until: Date.new(2026, 11, 6)
        )
      end

      it "keeps the parity anchored on the first occurrence after start_date" do
        dates = described_class.new(recurrence).dates_until(Date.new(2027, 1, 31))

        expect(dates.first).to eq(Date.new(2026, 11, 13))
        expect(dates).to all(satisfy { |date| ((date - Date.new(2026, 9, 4)) % 14).zero? })
      end
    end

    context "with a biweekly start_date on the target weekday and misaligned last_generated_until" do
      # start_date Fri 2026-09-04 is skipped, so the grid is anchored on
      # 09-18: 09-18, 10-02, 10-16, 10-30, 11-13, 11-27...
      let(:recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "biweekly",
          day_of_week: 5,
          start_date: Date.new(2026, 9, 4),
          last_generated_until: Date.new(2026, 11, 15)
        )
      end

      it "keeps the parity anchored on start_date + 14 days" do
        dates = described_class.new(recurrence).dates_until(Date.new(2027, 1, 31))

        expect(dates.first).to eq(Date.new(2026, 11, 27))
        expect(dates).to all(satisfy { |date| ((date - Date.new(2026, 9, 18)) % 14).zero? })
      end
    end

    context "with monthly day 31 and last_generated_until in a short month" do
      let(:recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "monthly_fixed_day",
          day_of_week: nil,
          day_of_month: 31,
          start_date: Date.new(2026, 1, 1),
          last_generated_until: Date.new(2026, 2, 28)
        )
      end

      it "resumes on the next month that has day 31" do
        dates = described_class.new(recurrence).dates_until(Date.new(2026, 8, 31))

        expected_dates = [[2026, 3, 31], [2026, 5, 31], [2026, 7, 31], [2026, 8, 31]].map { |ymd| Date.new(*ymd) }

        expect(dates).to eq(expected_dates)
      end
    end

    context "with last_generated_until exactly on the weekly grid" do
      let(:recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "weekly",
          day_of_week: 4,
          start_date: Date.new(2026, 9, 1),
          last_generated_until: Date.new(2026, 10, 29)
        )
      end

      it "starts on the next occurrence" do
        dates = described_class.new(recurrence).dates_until(Date.new(2026, 12, 31))

        expect(dates.first).to eq(Date.new(2026, 11, 5))
      end
    end

    context "with last_generated_until before the first occurrence" do
      let(:recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "weekly",
          day_of_week: 4,
          start_date: Date.new(2026, 9, 1),
          last_generated_until: Date.new(2026, 8, 1)
        )
      end

      it "starts on the first occurrence after start_date" do
        dates = described_class.new(recurrence).dates_until(Date.new(2026, 12, 31))

        expect(dates.first).to eq(Date.new(2026, 9, 3))
      end
    end

    context "with monthly last_generated_until before the target day in the same month" do
      let(:recurrence) do
        create(
          :medical_shift_recurrence,
          user: user,
          frequency: "monthly_fixed_day",
          day_of_week: nil,
          day_of_month: 20,
          start_date: Date.new(2026, 1, 1),
          last_generated_until: Date.new(2026, 3, 10)
        )
      end

      it "generates the occurrence in the same month" do
        dates = described_class.new(recurrence).dates_until(Date.new(2026, 6, 30))

        expect(dates.first).to eq(Date.new(2026, 3, 20))
        expect(dates).to all(satisfy { |date| date.day == 20 })
      end
    end
  end
end
