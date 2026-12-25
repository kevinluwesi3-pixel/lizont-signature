# frozen_string_literal: true

# Lizont (#1224) : les champs calculés. DocuSeal 3.4.1 ouvert montre le calcul en direct sur la page du signataire
# (formula_areas.vue, calculator.js sous licence MIT) mais son moteur le pose à 0 dans le PDF signé :
# Submitters::SubmitValues.calculate_formula_value est vide dans la version ouverte. On le calcule ici, avec une
# grammaire FERMÉE : des nombres, + - * /, des parenthèses ; jamais un eval, jamais un nom de fonction. Les formules
# viennent de Lizont seulement (lib/signature/formulas.ts : somme, produit, TVA, TTC) ; une formule hors de cette
# grammaire vaut 0, comme avant. Calcul EXACT (BigDecimal, aucun flottant), puis un seul arrondi au centime, la moitié
# loin de zéro : les mêmes centimes que le serveur et l'app (apps/ios/PlannerTests/Fixtures/signature_formules.json).
require 'bigdecimal'

module LizontFormulas
  # L'éditeur borne un calcul à 100 champs dépliés (FORMULA_LEAVES_MAX, lib/signature/formulas.ts) : moins de 2 000
  # éléments ; la borne ici est large et sûre (profondeur de parenthèses comprise), jamais atteinte par une formule de Lizont.
  MAX_TOKENS = 6000
  MAX_DEPTH = 400
  NUMBER = /\A\d+(?:\.\d+)?\z/
  TOKEN = %r{\d+(?:\.\d+)?|[-+*/()]|\S}
  # Le même nombre que normalizeNumber (TS) et SignatureField.normalizedNumber (Swift) : 15 chiffres, 6 décimales.
  VALUE = /\A(-?)(\d{1,15})(?:[.,](\d{1,6}))?\z/

  # La valeur d'un champ en nombre exact : « 80,50 », « 2 500 » ; vide, illisible ou trop long = 0.
  def self.number(value)
    text = value.is_a?(Array) ? value.first.to_s : value.to_s
    text = text.gsub(/[[:space:]]/, '')
    m = VALUE.match(text)
    return BigDecimal('0') unless m

    BigDecimal("#{m[1]}#{m[2]}.#{m[3] || '0'}")
  end

  # Le plus grand montant posé (10^15 unités, comme les 15 chiffres d'une valeur) : au-delà, aucun résultat.
  LIMIT = BigDecimal('1e15')

  # Le résultat arrondi au centime (BigDecimal), nil hors de la grammaire, :too_large hors de la plage.
  def self.compute(formula, values)
    text = formula.to_s.gsub(/\{\{([^}]+)\}\}/) { "(#{number(values[Regexp.last_match(1)]).to_s('F')})" }
    tokens = text.scan(TOKEN)
    return nil if tokens.empty? || tokens.size > MAX_TOKENS
    return nil unless tokens.all? { |t| t.match?(NUMBER) || %w[+ - * / ( )].include?(t) }

    parser = Parser.new(tokens)
    result = parser.expression
    return nil unless parser.done? && result.finite?

    # La moitié loin de zéro (BigDecimal::ROUND_HALF_UP le fait aussi pour un négatif : -0,005 -> -0,01).
    rounded = result.round(2, BigDecimal::ROUND_HALF_UP)
    rounded.abs >= LIMIT ? :too_large : rounded
  rescue ZeroDivisionError, ArgumentError, FloatDomainError
    nil
  end

  # Le nombre posé : 0 hors de la grammaire ou de la plage, jamais Infinity.
  def self.evaluate(formula, values)
    rounded = compute(formula, values)
    return 0 unless rounded.is_a?(BigDecimal)

    rounded == rounded.to_i ? rounded.to_i : rounded.to_f
  end

  def self.too_large?(formula, values)
    compute(formula, values) == :too_large
  end

  # Le résultat en centimes entiers (les cas partagés) ; nil hors de la plage.
  def self.cents(formula, values)
    return nil if too_large?(formula, values)

    (BigDecimal(evaluate(formula, values).to_s) * 100).round.to_i
  end

  # expression := terme (('+' | '-') terme)* ; terme := facteur (('*' | '/') facteur)* ;
  # facteur := '-' facteur | '(' expression ')' | nombre.
  class Parser
    def initialize(tokens)
      @tokens = tokens
      @at = 0
      @depth = 0
    end

    def done?
      @at == @tokens.size
    end

    def expression
      value = term
      while %w[+ -].include?(peek)
        op = take
        value = op == '+' ? value + term : value - term
      end
      value
    end

    def term
      value = factor
      while %w[* /].include?(peek)
        op = take
        right = factor
        raise ZeroDivisionError if op == '/' && right.zero?

        value = op == '*' ? value * right : value.div(right, 40)
      end
      value
    end

    def factor
      @depth += 1
      raise ArgumentError, 'trop imbriquée' if @depth > MAX_DEPTH

      value = factor_inner
      @depth -= 1
      value
    end

    def factor_inner
      token = take
      raise ArgumentError, 'fin de formule' if token.nil?
      return -factor if token == '-'

      if token == '('
        value = expression
        raise ArgumentError, 'parenthèse' unless take == ')'

        return value
      end
      raise ArgumentError, 'nombre' unless token.match?(NUMBER)

      BigDecimal(token)
    end

    private

    def peek
      @tokens[@at]
    end

    def take
      token = @tokens[@at]
      @at += 1
      token
    end
  end

  # Le moteur : le calcul d'un champ nombre (le texte et la date restent ceux de DocuSeal).
  module Engine
    # Jamais d'exception ici : hors de la plage, 0 (le jugement vient après le retrait des champs cachés).
    def calculate_formula_value(formula, values, _submission)
      LizontFormulas.evaluate(formula, values)
    end

    # Troisième relecture : on retire D'ABORD les champs cachés (leurs conditions non remplies), puis on juge la plage de
    # chaque total VISIBLE de ce signataire. Un montant énorme dans un champ caché, ou un total caché, ne bloque jamais la
    # signature ; un total visible hors de la plage la refuse (le signataire corrige), jamais un 0 posé en silence.
    # Même ordre que le serveur (evaluateCents, `hidden`) et l'app (SignatureField.evaluateCents).
    def build_formula_values(submitter, submission_values: nil)
      computed = super
      lizont_judge_range!(submitter, computed, submission_values)
      computed
    end

    def lizont_judge_range!(submitter, computed, submission_values)
      submission = submitter.submission
      fields = submission.template_fields || submission.template.fields
      index = submission.fields_uuid_index
      base = submission_values || (submission.template_submitters.size > 1 ? merge_submitters_values(submitter) : submitter.values)
      merged = base.merge(computed)
      hidden = fields.reject { |f| check_field_conditions(merged, f, index) }.map { |f| f['uuid'] }
      visible = merged.except(*hidden)
      fields.each do |f|
        next if f['submitter_uuid'] != submitter.uuid || f['type'] != 'number' || hidden.include?(f['uuid'])

        formula = f.dig('preferences', 'formula')
        next if formula.blank?

        normalized = normalize_formula(formula, submission, submission_values: visible)
        raise Submitters::SubmitValues::ValidationError, 'Montant trop grand' if LizontFormulas.too_large?(normalized, visible)
      end
    end
  end
end

if defined?(Rails)
  Rails.application.config.to_prepare do
    next unless defined?(Submitters::SubmitValues)
    next if Submitters::SubmitValues.singleton_class.ancestors.include?(LizontFormulas::Engine)

    Submitters::SubmitValues.singleton_class.prepend(LizontFormulas::Engine)
  end
end
