DROP POLICY IF EXISTS ch_delivery_private_insert ON storage.objects;

CREATE POLICY ch_delivery_private_insert
ON storage.objects
FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id = 'ch-client-delivery'
  AND public.can_upload_delivery_storage_path(name)
  AND COALESCE(metadata->>'mimetype', '') IN (
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  )
  AND COALESCE(
    metadata->>'size',
    metadata->>'contentLength',
    '0'
  ) ~ '^[0-9]+$'
  AND COALESCE(
    metadata->>'size',
    metadata->>'contentLength',
    '0'
  )::bigint BETWEEN 1 AND 26214400
);
