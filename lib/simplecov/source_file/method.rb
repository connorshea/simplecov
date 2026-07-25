# frozen_string_literal: true

module SimpleCov
  class SourceFile
    # Represents a single method detected in coverage data.
    # Provides helpers similar to Branch for coverage status.
    class Method
      attr_reader :source_file, :coverage, :class_name, :method_name,
                  :start_line, :start_col, :end_line, :end_col

      def initialize(source_file, info, coverage)
        @source_file = source_file
        @class_name, @method_name, @start_line, @start_col, @end_line, @end_col = info
        @coverage = coverage
      end

      def covered?
        !skipped? && coverage.positive?
      end

      def skipped?
        return @skipped if defined?(@skipped)

        @skipped = all_lines_skipped?
      end

      # Flag the method as skipped directly, without going through its lines.
      def skipped!
        @skipped = true
      end

      def missed?
        !skipped? && coverage.zero?
      end

      def lines
        @lines ||= start_line && end_line ? source_file.lines[(start_line - 1)..(end_line - 1)] || [] : []
      end

      # Whether this method's source range intersects the given inclusive line range.
      def overlaps_with?(line_range)
        return false unless start_line && end_line

        start_line <= line_range.end && end_line >= line_range.begin
      end

      def to_s
        "#{class_name}##{method_name}"
      end

    private

      # Equivalent to `lines.all?(&:skipped?)`, without materializing the
      # slice of the file's lines this method spans — every method in
      # every file asks this, and the answer never needs the slice itself.
      # A method whose range is unknown spans no lines, which `#lines`
      # reports as an empty slice — and an empty slice is vacuously "all
      # skipped". So is a range starting past the last line of the file:
      # clamping the end index to the file leaves nothing to iterate.
      def all_lines_skipped?
        first_line = start_line
        last_line = end_line
        return true unless first_line&.positive? && last_line

        file_lines = source_file.lines
        last_index = [last_line - 1, file_lines.size - 1].min
        (first_line - 1).upto(last_index) { |index| return false unless file_lines.fetch(index).skipped? }
        true
      end
    end
  end
end
