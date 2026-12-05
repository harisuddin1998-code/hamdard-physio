-- Launch cities and areas (approximate area centroids, used for radius matching).
insert into public.cities (id, name) values
  (1, 'Lahore'), (2, 'Karachi'), (3, 'Islamabad'), (4, 'Rawalpindi')
on conflict do nothing;
select setval('public.cities_id_seq', (select max(id) from public.cities));

insert into public.areas (city_id, name, lat, lng) values
  (1, 'DHA Phase 5',       31.4697, 74.4093),
  (1, 'DHA Phase 6',       31.4800, 74.4500),
  (1, 'Gulberg III',       31.5115, 74.3463),
  (1, 'Model Town',        31.4835, 74.3256),
  (1, 'Garden Town',       31.5016, 74.3226),
  (1, 'Faisal Town',       31.4782, 74.3054),
  (1, 'Johar Town',        31.4697, 74.2728),
  (1, 'Allama Iqbal Town', 31.5137, 74.2862),
  (1, 'Wapda Town',        31.4314, 74.2660),
  (1, 'Cantt',             31.5167, 74.3833),
  (1, 'Bahria Town',       31.3676, 74.1846),
  (2, 'Clifton',           24.8138, 67.0300),
  (2, 'DHA Phase 6',       24.7980, 67.0620),
  (2, 'PECHS',             24.8700, 67.0640),
  (2, 'Saddar',            24.8556, 67.0225),
  (2, 'Gulshan-e-Iqbal',   24.9180, 67.0971),
  (2, 'Gulistan-e-Johar',  24.9100, 67.1300),
  (2, 'North Nazimabad',   24.9420, 67.0450),
  (2, 'Nazimabad',         24.9120, 67.0300),
  (3, 'F-6',               33.7260, 73.0760),
  (3, 'F-7',               33.7215, 73.0560),
  (3, 'F-10',              33.6950, 73.0130),
  (3, 'G-9',               33.6880, 73.0310),
  (3, 'G-11',              33.6700, 72.9980),
  (3, 'E-11',              33.6980, 72.9760),
  (3, 'I-8',               33.6670, 73.0750),
  (3, 'Bani Gala',         33.7200, 73.1500),
  (3, 'DHA Islamabad',     33.5300, 73.1600),
  (4, 'Saddar',            33.5960, 73.0500),
  (4, 'Satellite Town',    33.6350, 73.0700),
  (4, 'Westridge',         33.6000, 72.9950),
  (4, 'Chaklala Scheme III', 33.5800, 73.0900),
  (4, 'Bahria Town Phase 7', 33.5250, 73.1000)
on conflict do nothing;
