module MoneyFormat
  module_function

  def brl(cents)
    return "a confirmar" if cents.nil?

    sign = cents.negative? ? "-" : ""
    whole, frac = cents.abs.divmod(100)
    grouped = whole.to_s.reverse.gsub(/(\d{3})(?=\d)/, '\\1.').reverse
    "#{sign}R$ #{grouped},#{format("%02d", frac)}"
  end
end
