-- Balancing data. This is production reference data, not a development seed.

insert into sim.config (key, value, note) values
  ('base_housing', 160, 'Residents the landing settlement can hold'),
  ('base_storage', 4000, 'Storage limit per material before depots'),
  ('base_research_storage', 300, 'Research held without laboratories'),
  ('research_storage_per_lab', 500, 'Extra research held per laboratory level'),
  ('credits_per_head', 1.6, 'Treasury credits per resident per hour'),
  ('biomass_per_head', 0.5, 'Biomass per resident per hour'),
  ('participation', 0.6, 'Share of residents available to work'),
  ('arrears_factor', 0.6, 'Output while upkeep cannot be paid'),
  ('stipend_share', 0.05, 'Share of treasury income paid to the founder'),
  ('growth_share', 0.015, 'Population step as a share of housing, every two minutes'),
  ('decline_share', 0.005, 'Population step when biomass runs out, every two minutes'),
  ('population_floor', 80, 'Population never falls below this through shortage'),
  ('reserve_hours', 8, 'Biomass reserve, in hours, that lets population outgrow supply'),
  ('construction_slots', 1, 'Concurrent construction orders'),
  ('max_segments', 60000, 'Segments processed by one reconciliation'),
  ('start_population', 120, 'Residents at founding'),
  ('start_minerals', 1500, 'Minerals at founding'),
  ('start_biomass', 500, 'Biomass at founding'),
  ('start_credits', 1500, 'Treasury at founding'),
  ('personal_grant', 250, 'Personal credits at registration'),
  ('report_threshold', 3, 'Distinct reports that hide a post pending review');

insert into public.eras (key, ordinal, name, summary, unlocks, max_facility_level, requirements, personal_grant, is_open) values
  ('foundation', 1, 'Foundation Era', 'Establish power, extraction and a first settlement.',
   '{"Energy and extraction","Habitation","Research laboratories"}', 5, '[]', 0, true),
  ('industrial', 2, 'Industrial Era', 'Turn raw minerals into alloys and scale the settlement into a society.',
   '{"Manufacturing","Facility levels to 12","Industrial research"}', 12,
   '[{"kind":"facility","key":"solar_array","target":4},{"kind":"facility","key":"extractor","target":4},
     {"kind":"population","key":"population","target":450},{"kind":"technology","key":"metallurgy","target":1}]', 500, true),
  ('connected', 3, 'Connected Era', 'Join the wider network of civilizations.',
   '{"Communications relay","Fusion power","Facility levels to 20"}', 20,
   '[{"kind":"facility","key":"manufactory","target":5},{"kind":"facility","key":"laboratory","target":7},
     {"kind":"population","key":"population","target":1400},{"kind":"technology","key":"signal_theory","target":1}]', 2000, true),
  ('orbital', 4, 'Orbital Era', 'Satellites, surveys and orbital infrastructure.', '{}', 30, '[]', 0, false),
  ('interstellar', 5, 'Interstellar Era', 'Travel, colonies and trade routes.', '{}', 40, '[]', 0, false),
  ('galactic', 6, 'Galactic Era', 'Megastructures and universe-wide infrastructure.', '{}', 50, '[]', 0, false),
  ('ascendant', 7, 'Ascendant Era', 'Experimental physics and extraordinary technology.', '{}', 60, '[]', 0, false);

insert into public.technologies (key, discipline, era, name, summary, effects, cost_research, cost_credits, cost_biomass, duration_s, is_landmark, sort) values
  ('photovoltaics','energy','foundation','Tuned photovoltaics','Match collector chemistry to the light of the host star.','[{"target":"solar_array","add":0.15}]',30,40,0,60,false,10),
  ('seismic_survey','engineering','foundation','Seismic survey','Map ore bodies before cutting into them.','[{"target":"minerals","add":0.15}]',40,60,0,90,false,20),
  ('hydroponics','biology','foundation','Closed hydroponics','Grow crops without depending on local soil.','[{"target":"biomass","add":0.20}]',40,40,60,90,false,30),
  ('computing','computing','foundation','Shared computation','Give every laboratory access to the same machines.','[{"target":"research","add":0.15}]',60,80,0,150,false,40),
  ('accounting','economics','foundation','Public accounting','Publish the treasury. Collection improves.','[{"target":"credits","add":0.10}]',70,60,0,180,false,50),
  ('modular_construction','engineering','foundation','Modular construction','Standard components shorten every project.','[{"target":"build_time","add":-0.15}]',120,120,0,300,false,60),
  ('metallurgy','engineering','foundation','Metallurgy','Smelt structural alloys at useful scale.','[]',160,160,0,420,true,70),
  ('freight','transportation','foundation','Surface freight','Move and hold materials between districts.','[{"target":"storage","add":0.25}]',140,140,0,420,false,80),
  ('optical_astronomy','astronomy','foundation','Optical astronomy','A first systematic catalogue of the night sky.','[{"target":"research","add":0.10}]',180,120,0,600,false,90),
  ('grid_balancing','energy','industrial','Grid balancing','Shift load across the day instead of wasting it.','[{"target":"power","add":0.20}]',420,500,0,1800,false,110),
  ('process_automation','computing','industrial','Process automation','Machines take over routine work.','[{"target":"jobs","add":-0.20}]',520,650,0,2700,false,120),
  ('parallel_construction','engineering','industrial','Parallel construction','Train a second construction corps.','[{"target":"slots","add":1}]',650,900,0,3600,false,130),
  ('alloy_refinement','engineering','industrial','Alloy refinement','More usable metal from each tonne of ore.','[{"target":"alloys","add":0.20}]',700,800,0,5400,false,140),
  ('crop_genetics','biology','industrial','Crop genetics','Strains bred for this planet.','[{"target":"biomass","add":0.25}]',600,500,800,5400,false,150),
  ('market_theory','economics','industrial','Market theory','Understand what residents value and why.','[{"target":"credits","add":0.15}]',800,600,0,7200,false,160),
  ('maglev','transportation','industrial','Magnetic transit','Freight and people at speed between districts.','[{"target":"storage","add":0.40}]',900,1200,0,7200,false,170),
  ('orbital_mechanics','astronomy','industrial','Orbital mechanics','Predict the motion of everything in the system.','[{"target":"research","add":0.15}]',1300,1000,0,10800,true,180),
  ('signal_theory','computing','industrial','Signal theory','Carry information between stars without losing it.','[]',1800,1800,0,14400,true,190),
  ('plasma_physics','physics','industrial','Plasma physics','Contain matter hotter than a stellar surface.','[{"target":"research","add":0.10}]',2100,2000,0,18000,true,200),
  ('controlled_fusion','physics','connected','Controlled fusion','Sustain a reaction that gives back more than it takes.','[]',3600,4500,0,28800,true,210),
  ('network_economics','economics','connected','Network economics','Price information as carefully as material.','[{"target":"credits","add":0.20}]',3200,3000,0,21600,false,220),
  ('closed_biosphere','biology','connected','Closed biosphere','Recycle every nutrient the settlement uses.','[{"target":"biomass","add":0.30},{"target":"housing","add":0.10}]',4200,3500,4000,36000,true,230),
  ('autonomous_industry','engineering','connected','Autonomous industry','Whole facilities that run and repair themselves.','[{"target":"jobs","add":-0.20},{"target":"minerals","add":0.15}]',5200,6000,0,43200,true,240);

insert into public.technology_prerequisites values
  ('modular_construction','seismic_survey'), ('metallurgy','seismic_survey'), ('freight','seismic_survey'),
  ('optical_astronomy','computing'), ('accounting','computing'),
  ('grid_balancing','photovoltaics'), ('process_automation','computing'), ('parallel_construction','modular_construction'),
  ('alloy_refinement','metallurgy'), ('crop_genetics','hydroponics'), ('market_theory','accounting'), ('maglev','freight'),
  ('orbital_mechanics','optical_astronomy'), ('signal_theory','process_automation'), ('plasma_physics','grid_balancing'),
  ('plasma_physics','orbital_mechanics'),
  ('controlled_fusion','plasma_physics'), ('network_economics','market_theory'), ('network_economics','signal_theory'),
  ('closed_biosphere','crop_genetics'), ('autonomous_industry','process_automation'), ('autonomous_industry','alloy_refinement');

insert into public.facility_types (key, era, requires_technology, name, summary, output_kind, output_base, output_curve, planet_modifier,
  input_minerals, power_draw, jobs, upkeep, is_automated, can_idle,
  cost_minerals, cost_biomass, cost_credits, cost_alloys, alloys_from_level, cost_growth, duration_s, duration_growth, sort) values
  ('solar_array','foundation',null,'Solar array','Collects starlight. Runs without staff.','power',20,0.05,'solar', 0,0,0,3,true,false, 60,0,40,20,6,1.55,10,1.72,10),
  ('extractor','foundation',null,'Mineral extraction','Cuts and grades ore for construction and industry.','minerals',600,0.06,'mineral', 0,8,30,10,false,true, 80,0,50,25,6,1.55,15,1.72,20),
  ('farm','foundation',null,'Biomass cultivation','Feeds the population and supplies biology research.','biomass',240,0.05,'biomass', 0,5,20,7,false,true, 90,0,50,20,6,1.55,20,1.72,30),
  ('habitation','foundation',null,'Habitation district','Housing for residents, who work and pay tax.','housing',120,0.04,null, 0,3,0,8,true,false, 120,40,80,30,6,1.55,30,1.72,40),
  ('laboratory','foundation',null,'Research laboratory','Produces the research that technologies require.','research',90,0.05,'research', 0,10,25,16,false,true, 160,0,140,40,6,1.55,40,1.72,50),
  ('storage','foundation',null,'Resource storage','Raises the limit for every material.','storage',5000,0.10,null, 0,1,0,3,true,false, 140,0,60,25,6,1.50,25,1.70,60),
  ('manufactory','industrial','metallurgy','Manufactory','Smelts minerals into structural alloys.','alloys',90,0.05,null, 3,20,45,24,false,true, 600,0,450,0,1,1.60,180,1.70,70),
  ('relay','connected','signal_theory','Communications relay','Sells bandwidth and data to other civilizations.','credits',420,0.05,null, 0,45,60,110,false,true, 4000,0,3000,900,1,1.62,2400,1.62,80),
  ('fusion_reactor','connected','controlled_fusion','Fusion reactor','Dense, constant power independent of sunlight.','power',320,0.06,null, 0,0,0,120,true,false, 9000,0,8000,2600,1,1.65,7200,1.60,90);

insert into sim.reserved_usernames select unnest(array['epoch','wavlabs','admin','administrator','moderator','mod','support',
  'system','official','staff','security','help','root','signal','exchange','universe','identity','null','undefined']);
