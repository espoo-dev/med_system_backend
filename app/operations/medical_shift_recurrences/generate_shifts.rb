# frozen_string_literal: true

module MedicalShiftRecurrences
  # Generates the recurrence's shifts up to target_date. Shared by Create and
  # GeneratePending so both build shifts with the same attributes.
  #
  # last_generated_until means "every occurrence up to this date has been
  # handled": it becomes target_date when all dates succeed, or the day before
  # the first date whose shift could not be created, so the next run retries
  # it. Dates that already have a shift for this recurrence - including
  # soft-deleted ones, so a shift the user removed is not brought back - are
  # skipped, which makes running it again harmless.
  class GenerateShifts < Actor
    input :medical_shift_recurrence, type: MedicalShiftRecurrence
    input :target_date, type: Date

    output :created_shifts, type: Array, default: -> { [] }
    output :skipped_dates, type: Array, default: -> { [] }
    output :failed_date, type: Date, allow_nil: true, default: nil

    def call
      initialize_outputs

      # Row lock serializes concurrent runs for the same recurrence (cron
      # overlapping a Create or another cron), which would otherwise both pass
      # the existing-dates check and duplicate shifts. It also reloads the
      # recurrence, so last_generated_until is read fresh.
      medical_shift_recurrence.with_lock do
        generate(pending_dates)
        update_last_generated_until
      end
      log_result
    end

    private

    def initialize_outputs
      self.created_shifts = []
      self.skipped_dates = []
      self.failed_date = nil
    end

    def pending_dates
      @pending_dates ||= RecurrenceDateCalculatorService.new(medical_shift_recurrence).dates_until(target_date)
    end

    def generate(dates)
      existing_dates = existing_shift_dates(dates)

      dates.each do |date|
        next skipped_dates << date if existing_dates.include?(date)

        shift = create_shift(date)
        break self.failed_date = date unless shift

        created_shifts << shift
      end
    end

    def existing_shift_dates(dates)
      return Set.new if dates.empty?

      MedicalShift
        .with_deleted
        .where(medical_shift_recurrence_id: medical_shift_recurrence.id, start_date: dates)
        .pluck(:start_date)
        .to_set
    end

    def create_shift(date)
      result = MedicalShifts::Create.result(
        attributes: shift_attributes(date),
        user_id: medical_shift_recurrence.user_id
      )
      return result.medical_shift if result.success?

      log_shift_failure(date, result.medical_shift)
      nil
    end

    def shift_attributes(date)
      {
        start_date: date,
        start_hour: medical_shift_recurrence.start_hour,
        workload: medical_shift_recurrence.workload,
        hospital_name: medical_shift_recurrence.hospital_name,
        amount_cents: medical_shift_recurrence.amount_cents,
        color: medical_shift_recurrence.color,
        medical_shift_recurrence_id: medical_shift_recurrence.id,
        paid: false
      }
    end

    def update_last_generated_until
      covered_until = failed_date ? failed_date - 1.day : target_date
      previous = medical_shift_recurrence.last_generated_until
      return if previous && previous >= covered_until

      medical_shift_recurrence.update!(last_generated_until: covered_until)
    end

    def log_result
      Rails.logger.public_send(
        failed_date ? :warn : :info,
        "MedicalShiftRecurrences::GenerateShifts finished " \
        "recurrence_id=#{medical_shift_recurrence.id} user_id=#{medical_shift_recurrence.user_id} " \
        "target_date=#{target_date} last_generated_until=#{medical_shift_recurrence.last_generated_until} " \
        "dates_count=#{pending_dates.size} first_date=#{pending_dates.first} " \
        "shifts_created_ids=#{created_shifts.map(&:id)} skipped_dates=#{skipped_dates} failed_date=#{failed_date}"
      )
    end

    def log_shift_failure(date, shift)
      Rails.logger.error(
        "MedicalShiftRecurrences::GenerateShifts shift creation failed " \
        "recurrence_id=#{medical_shift_recurrence.id} user_id=#{medical_shift_recurrence.user_id} " \
        "date=#{date} errors=#{shift&.errors&.full_messages&.join(', ')}"
      )
    end
  end
end
