# frozen_string_literal: true

require "ripper"

module SimpleCov
  class SourceFile
    # `Coverage.result` reports condition and method keys as Ruby
    # arrays. When the resultset is round-tripped through JSON those
    # array keys become their stringified inspect form, so this parser
    # walks the literal back into a real Array without using `eval` (see
    # #801). The grammar covers symbols, strings, integers, unary minus,
    # and constant paths — every shape Coverage ever emits.
    module RubyDataParser
      # An element of the `inspect` output Coverage keys round-trip
      # through: a plain symbol, an integer, an escape-free
      # double-quoted string, a constant path (which `inspect` writes
      # unquoted), or an escape-free `#<Class:Foo>` receiver — which the
      # parser below treats as an opaque string anyway. Deliberately
      # narrow: anything it doesn't cover, such as an operator method
      # name or an escaped string, falls back to the full Ripper parse.
      # The quoted-string alternative precedes the two unquoted ones so
      # that a literal `"#<Class:Foo>"` string stays a string.
      SIMPLE_ELEMENT = /:[A-Za-z_]\w*[?!=]?|-?\d+|"[^"\\]*"|\#<[^>"\\]*>|[A-Z]\w*(?:::[A-Z]\w*)*/
      # A whole array literal built exclusively from those elements,
      # separated the way `Array#inspect` separates them.
      SIMPLE_ARRAY = /\A\[(?:#{SIMPLE_ELEMENT}(?:, #{SIMPLE_ELEMENT})*)?\]\z/
      INTEGER_ELEMENT = /\A-?\d/
      private_constant :SIMPLE_ELEMENT, :SIMPLE_ARRAY, :INTEGER_ELEMENT

    module_function

      # Tests use the real data structures (except for integration tests)
      # so no need to put them through here.
      def call(structure)
        return structure if structure.is_a?(Array)

        parse_array_string(structure.to_s)
      end

      # Parse a string like '[:if, 0, 3, 4, 3, 21]' or
      # '["ClassName", :method1, 2, 2, 5, 5]' back into a Ruby array.
      def parse_array_string(str)
        # Nearly every key Coverage emits is a flat list of symbols,
        # integers and plain strings, which is far cheaper to scan
        # directly than to hand to Ripper — a merge of JSON resultsets
        # parses one key per branch and method, per result file, and a
        # Ripper parse allocates dozens of nodes for each.
        simple = parse_simple_array_string(str)
        return simple if simple

        # Try plain Ripper first; only pre-quote `#<...>` inspect segments
        # if the input isn't already valid Ruby (otherwise we corrupt
        # `"#<Class:Foo>"` strings that *are* valid Ruby literals — exactly
        # the shape simplecov-on-simplecov method-coverage keys take).
        sexp = Ripper.sexp(str) || Ripper.sexp(quote_inspected_class_segments(str))
        # simplecov:disable — defensive: Ripper.sexp returning nil from both passes requires malformed input
        array_node = sexp&.dig(1, 0)
        # simplecov:enable
        raise ArgumentError, "expected array literal: #{str.inspect}" unless array_node && array_node[0] == :array

        Array(array_node[1]).map { |element| parse_element(element) }
      end

      # Returns the parsed array for the common `inspect` shapes, or nil
      # when the literal needs the full parser. Scanning is safe once the
      # whole string has matched `SIMPLE_ARRAY`: the string alternative is
      # the only one that can match at an opening quote, so a comma or
      # digit inside a quoted element is consumed as part of it.
      def parse_simple_array_string(str)
        return nil unless SIMPLE_ARRAY.match?(str)

        # `scan` is typed as possibly returning capture-group Arrays; this
        # pattern has no capture groups, so every element is a String.
        elements = _ = str.scan(SIMPLE_ELEMENT)
        elements.map { |element| parse_simple_element(element) }
      end

      # `start_with?` and `match?` are used in place of slicing off the
      # first character, so dispatching costs no allocation of its own.
      def parse_simple_element(element)
        return element.delete_prefix(":").to_sym if element.start_with?(":")
        return element.delete_prefix('"').delete_suffix('"') if element.start_with?('"')

        # Either an integer, or a constant path / `#<Class:Foo>` receiver,
        # both of which parse to their own text — the same String the
        # Ripper path builds for them.
        INTEGER_ELEMENT.match?(element) ? element.to_i : element
      end

      def parse_element(node)
        case node[0]
        when :@int, :unary                 then parse_integer_node(node)
        when :symbol_literal, :dyna_symbol then parse_symbol_node(node)
        when :string_literal               then unescape_ruby(string_literal_text(node[1]))
        when :var_ref                      then node.dig(1, 1) # `Foo`
        when :const_path_ref               then "#{parse_element(node[1])}::#{node[2][1]}" # `Foo::Bar`
        else
          # simplecov:disable — defensive fallback for unexpected Ripper node shapes
          raise ArgumentError, "unexpected element: #{node.inspect}"
          # simplecov:enable
        end
      end

      def parse_integer_node(node)
        node[0] == :@int ? node[1].to_i : -node[2][1].to_i
      end

      def parse_symbol_node(node)
        if node[0] == :symbol_literal
          node.dig(1, 1, 1).to_sym
        else
          unescape_ruby(string_literal_text(node[1])).to_sym
        end
      end

      # Concatenate the text fragments of a `:string_content` node. Ripper
      # may emit zero, one, or many `:@tstring_content` children depending
      # on the literal.
      def string_literal_text(string_content)
        Array(string_content[1..]).map { |child| child[1] }.join
      end

      # Undo the same backslash-prefix escapes the previous hand-rolled
      # parser undid: `\X` → `X` for any X. Escapes are rare, and `gsub`
      # allocates a MatchData plus a copy even when nothing matches, so
      # skip it for the common unescaped string.
      def unescape_ruby(raw)
        return raw unless raw.include?("\\")

        raw.gsub(/\\(.)/) { ::Regexp.last_match(1) }
      end

      # Method coverage keys can contain inspect-format class references
      # like `#<Class:Foo>` or `#<Class:0x...>`, which aren't valid Ruby
      # syntax. Wrap them in quotes so Ripper can parse the surrounding
      # array literal; downstream we treat them as opaque strings.
      def quote_inspected_class_segments(str)
        str.gsub(/#<[^>]*>/) { |segment| %("#{segment.gsub('"', '\\"')}") }
      end
    end
  end
end
