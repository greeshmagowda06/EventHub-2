const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const EVENT_DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const EVENT_TIME_RE = /^([01]\d|2[0-3]):[0-5]\d$/;

export const EVENT_CATEGORIES = [
  'Technology',
  'Cultural',
  'Workshop',
  'Sports',
  'Other'
];

const isPlainObject = (value) =>
  value !== null &&
  typeof value === 'object' &&
  !Array.isArray(value);

function isValidEventDate(value) {
  if (typeof value !== 'string' || !EVENT_DATE_RE.test(value)) {
    return false;
  }

  const parsedDate = new Date(`${value}T00:00:00.000Z`);

  return (
    !Number.isNaN(parsedDate.getTime()) &&
    parsedDate.toISOString().slice(0, 10) === value
  );
}

export function validateEvent(body) {
  if (!isPlainObject(body)) {
    return { error: 'Invalid event details' };
  }

  const {
    name,
    date,
    time,
    venue,
    category,
    description = ''
  } = body;

  if (
    typeof name !== 'string' ||
    !name.trim() ||
    name.trim().length > 100
  ) {
    return { error: 'Event name is required (maximum 100 characters)' };
  }

  if (!isValidEventDate(date)) {
    return { error: 'A valid event date is required' };
  }

  if (typeof time !== 'string' || !EVENT_TIME_RE.test(time)) {
    return { error: 'A valid event time is required' };
  }

  if (
    typeof venue !== 'string' ||
    !venue.trim() ||
    venue.trim().length > 120
  ) {
    return { error: 'Venue is required (maximum 120 characters)' };
  }

  if (
    typeof category !== 'string' ||
    !EVENT_CATEGORIES.includes(category)
  ) {
    return { error: 'Choose a valid event category' };
  }

  if (typeof description !== 'string' || description.length > 500) {
    return { error: 'Description must be 500 characters or fewer' };
  }

  return {
    data: {
      name: name.trim(),
      date: new Date(`${date}T00:00:00.000Z`),
      time,
      venue: venue.trim(),
      category,
      description: description.trim()
    }
  };
}

export function validateRegistration(body) {
  if (!isPlainObject(body)) {
    return { error: 'Invalid registration details' };
  }

  const { name, email, password } = body;

  if (
    typeof name !== 'string' ||
    !name.trim() ||
    name.trim().length > 80
  ) {
    return { error: 'Enter a valid name (maximum 80 characters)' };
  }

  if (
    typeof email !== 'string' ||
    email.length > 254 ||
    !EMAIL_RE.test(email.trim())
  ) {
    return { error: 'A valid email is required' };
  }

  if (
    typeof password !== 'string' ||
    password.length < 8 ||
    Buffer.byteLength(password) > 72
  ) {
    return { error: 'Password must be at least 8 characters and no more than 72 bytes' };
  }

  return {
    data: {
      name: name.trim(),
      email: email.trim().toLowerCase(),
      password
    }
  };
}

export function validateLogin(body) {
  if (!isPlainObject(body)) {
    return { error: 'Invalid login details' };
  }

  const { email, password } = body;

  if (
    typeof email !== 'string' ||
    !email.trim() ||
    email.length > 254 ||
    typeof password !== 'string' ||
    !password ||
    Buffer.byteLength(password) > 72
  ) {
    return { error: 'Email and password are required' };
  }

  return {
    data: {
      email: email.trim().toLowerCase(),
      password
    }
  };
}