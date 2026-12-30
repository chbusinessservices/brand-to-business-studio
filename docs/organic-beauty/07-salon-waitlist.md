# 07 — Salon / Head-Spa Waitlist Specification

**Status:** Form specification only; no live collection or messages enabled.

## Purpose
Measure local interest before the salon/head-spa is ready to accept bookings. A waitlist entry is not an appointment, reservation or promise of a launch date.

## Minimum fields
- First name (required).
- Email or mobile (at least one required).
- Preferred contact method (email/SMS).
- Service interest (optional, owner-approved categories).
- Broad availability window (optional).
- ZIP/neighborhood (optional; no precise location).
- Separate optional marketing opt-in (unchecked by default).

Do not collect date of birth, medical history, scalp conditions, medication, photos, payment details or other sensitive information.

## Consent copy for review
“By joining the Organic Beauty Co. salon interest list, you agree that Organic Beauty Co. may contact you about salon opening updates and availability using the contact method you selected. Joining the list does not reserve an appointment. You can ask to be removed at any time. See the Privacy Notice for how your information is used.”

Separate optional checkbox (unchecked): “I would also like product news and promotional updates by email/SMS. I can unsubscribe at any time.”

Client/privacy review is required. Store consent text/version, timestamp, source, channel and opt-out status.

## Workflow
1. Submit approved form; validate one contact method and required consent.
2. Send neutral confirmation without promising a date or appointment.
3. Store minimum fields with restricted access.
4. Tag broad service interest and geography for capacity planning.
5. Send opening updates only under approved consent.
6. When booking is authorized, invite the list to the live booking flow; do not auto-create appointments.
7. Honor unsubscribe and deletion requests.

## Readiness gates
Confirm services/location/launch window/capacity; approve privacy and consent wording, retention and notification owner; select restricted form destination; test synthetic records in isolated staging; verify duplicate detection, rate limiting, spam protection, export/deletion; approve public launch separately.

Metrics: valid opt-ins, source/channel, service-interest mix, broad geography, confirmation delivery and eventual booking conversion. Never purchase contacts.
