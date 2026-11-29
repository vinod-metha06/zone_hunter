-- ==============================================================================
-- ZoneHunter - Supabase Setup & Realtime Configuration
-- ==============================================================================
-- ZoneHunter runs as a zero-backend client-authoritative game using Supabase
-- Realtime Broadcast and Presence.
--
-- Run this script in the Supabase SQL Editor (Dashboard > SQL Editor) to ensure
-- Realtime broadcast and presence channels are fully authorized and active.
-- ==============================================================================

-- 1. Ensure the realtime schema & publication exist
CREATE SCHEMA IF NOT EXISTS realtime;

-- 2. Configure Realtime authorization for anonymous clients (Broadcast & Presence)
-- Realtime channels ('zone_hunter_<ROOM_ID>') use client-to-client broadcast messages.
-- In Supabase Realtime v2, allow the 'anon' role to broadcast and track presence:

DO $$
BEGIN
  -- Grant necessary schema permissions to anon and authenticated roles
  GRANT USAGE ON SCHEMA public TO anon, authenticated;
  GRANT USAGE ON SCHEMA realtime TO anon, authenticated;
EXCEPTION
  WHEN OTHERS THEN
    RAISE NOTICE 'Permissions already assigned or managed by Supabase Cloud.';
END $$;

-- ==============================================================================
-- Optional: Persistent Match History & Leaderboard Table
-- If you want to store finished match records, eliminate events, and leaderboards:
-- ==============================================================================

CREATE TABLE IF NOT EXISTS public.zone_matches (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  room_code VARCHAR(16) NOT NULL,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  ended_at TIMESTAMPTZ,
  winning_role VARCHAR(16),
  total_players INT DEFAULT 0,
  initial_radius_meters FLOAT DEFAULT 500.0,
  final_radius_meters FLOAT DEFAULT 20.0,
  host_name VARCHAR(64)
);

CREATE TABLE IF NOT EXISTS public.zone_match_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  match_id UUID REFERENCES public.zone_matches(id) ON DELETE CASCADE,
  event_type VARCHAR(32) NOT NULL, -- 'tag', 'revive', 'knockout', 'flare_fired', 'airdrop_looted'
  actor_name VARCHAR(64),
  target_name VARCHAR(64),
  lat FLOAT,
  lng FLOAT,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Enable Row Level Security (RLS) with open read/write for demo/game clients
ALTER TABLE public.zone_matches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.zone_match_events ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  CREATE POLICY "Allow public read on zone_matches"
    ON public.zone_matches FOR SELECT USING (true);
  CREATE POLICY "Allow public insert on zone_matches"
    ON public.zone_matches FOR INSERT WITH CHECK (true);
  CREATE POLICY "Allow public update on zone_matches"
    ON public.zone_matches FOR UPDATE USING (true);

  CREATE POLICY "Allow public read on zone_match_events"
    ON public.zone_match_events FOR SELECT USING (true);
  CREATE POLICY "Allow public insert on zone_match_events"
    ON public.zone_match_events FOR INSERT WITH CHECK (true);
EXCEPTION
  WHEN duplicate_object THEN
    NULL;
END $$;

-- Enable Realtime publication on matches if persistent tables are watched
DO $$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.zone_matches;
EXCEPTION
  WHEN duplicate_object THEN NULL;
  WHEN undefined_object THEN NULL;
END $$;

COMMENT ON TABLE public.zone_matches IS 'ZoneHunter match session records';
COMMENT ON TABLE public.zone_match_events IS 'ZoneHunter real-time game events and tag logs';
