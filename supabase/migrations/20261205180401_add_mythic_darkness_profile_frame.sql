-- Add the Mythic Darkness profile frame without changing existing frame IDs.
ALTER TABLE private.user_profile_frame_preferences
    DROP CONSTRAINT user_profile_frame_preferences_frame_id_check;

ALTER TABLE private.user_profile_frame_preferences
    ADD CONSTRAINT user_profile_frame_preferences_frame_id_check
    CHECK (frame_id = ANY (ARRAY['bronze'::text, 'silver'::text, 'gold'::text, 'darkness'::text]));
