///|
/// Normalize an RFC 2822 date (as used by RSS pubDate) to ISO-8601 UTC.
/// Returns "" when the input cannot be parsed.
pub fn parse_rfc2822_date(input : String) -> String {
  let parts = input
    .trim()
    .to_owned()
    .split(" ")
    .map(fn(v) { v.to_owned() })
    .collect()
  if parts.length() < 6 {
    return ""
  }
  let day = parse_int(parts[1])
  let month = month_number(parts[2])
  let year = parse_int(parts[3])
  if day < 1 ||
    day > 31 ||
    month < 1 ||
    month > 12 ||
    year < 1900 ||
    year > 9999 {
    return ""
  }
  if day > days_in_month(year, month) {
    return ""
  }
  let clock = parts[4].split(":").map(fn(v) { v.to_owned() }).collect()
  if clock.length() != 3 {
    return ""
  }
  let hour = parse_int(clock[0])
  let minute = parse_int(clock[1])
  let second = parse_int(clock[2])
  if hour < 0 ||
    hour > 23 ||
    minute < 0 ||
    minute > 59 ||
    second < 0 ||
    second > 59 {
    return ""
  }
  let offset = timezone_offset_minutes(parts[5])
  if offset == 99999 {
    return ""
  }

  let mut y = year
  let mut m = month
  let mut d = day
  let mut mins = hour * 60 + minute - offset
  while mins < 0 {
    mins = mins + 1440
    d = d - 1
    if d == 0 {
      m = m - 1
      if m == 0 {
        y = y - 1
        m = 12
      }
      d = days_in_month(y, m)
    }
  }
  while mins >= 1440 {
    mins = mins - 1440
    d = d + 1
    if d > days_in_month(y, m) {
      d = 1
      m = m + 1
      if m > 12 {
        y = y + 1
        m = 1
      }
    }
  }

  y.to_string() +
  "-" +
  pad2(m) +
  "-" +
  pad2(d) +
  "T" +
  pad2(mins / 60) +
  ":" +
  pad2(mins % 60) +
  ":" +
  pad2(second) +
  "Z"
}

///|
fn parse_int(s : String) -> Int32 {
  if s.length() == 0 {
    return -1
  }
  let mut n = 0
  let mut i = 0
  while i < s.length() {
    let code = s[i].to_int()
    if code < 48 || code > 57 {
      return -1
    }
    n = n * 10 + code - 48
    i = i + 1
  }
  n
}

///|
fn month_number(name : String) -> Int32 {
  match name {
    "Jan" => 1
    "Feb" => 2
    "Mar" => 3
    "Apr" => 4
    "May" => 5
    "Jun" => 6
    "Jul" => 7
    "Aug" => 8
    "Sep" => 9
    "Oct" => 10
    "Nov" => 11
    "Dec" => 12
    _ => -1
  }
}

///|
fn timezone_offset_minutes(tz : String) -> Int32 {
  let upper = tz.to_upper()
  if upper == "GMT" || upper == "UTC" || upper == "Z" || upper == "+0000" {
    return 0
  }
  if upper.length() != 5 {
    return 99999
  }
  let sign = upper[0].to_int()
  if sign != 43 && sign != 45 {
    return 99999
  }
  let hh = parse_int(upper[1:3].to_owned())
  let mm = parse_int(upper[3:5].to_owned())
  if hh < 0 || hh > 23 || mm < 0 || mm > 59 {
    return 99999
  }
  let total = hh * 60 + mm
  if sign == 43 {
    total
  } else {
    -total
  }
}

///|
fn days_in_month(year : Int32, month : Int32) -> Int32 {
  match month {
    2 => if is_leap_year(year) { 29 } else { 28 }
    4 | 6 | 9 | 11 => 30
    _ => 31
  }
}

///|
fn is_leap_year(year : Int32) -> Bool {
  year % 400 == 0 || (year % 4 == 0 && year % 100 != 0)
}

///|
fn pad2(n : Int32) -> String {
  if n < 10 {
    "0" + n.to_string()
  } else {
    n.to_string()
  }
}
