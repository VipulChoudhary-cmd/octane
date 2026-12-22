"""Maintain a small original factual catalogue; no scraped descriptions/images.
Range/efficiency values below are Octane planning assumptions, NOT OEM claims.
"""
import json,re
from pathlib import Path
root=Path(__file__).resolve().parents[2]
rows=[]
def add(make, model, variants, source, category='Car / SUV', edition='Selected India powertrains'):
    for variant,energy in variants:
        electric=energy=='ELECTRIC'
        bike=category=='Motorcycle / scooter'
        efficiency=({'PETROL':40,'CNG':65,'DIESEL':30,'ELECTRIC':25} if bike else
                    {'PETROL':15,'DIESEL':17,'CNG':22,'ELECTRIC':5})[energy]
        distance=({'PETROL':250,'CNG':100,'ELECTRIC':70} if bike else
                  {'PETROL':400,'DIESEL':550,'CNG':180,'ELECTRIC':250})[energy]
        battery=re.search(r'([\d.]+) kWh',variant)
        if electric and battery:distance=round(float(battery[1])*efficiency)
        connectors=[] if not electric or bike else ['type2_combo','type2','type2_cable']
        if model=='Comet EV':connectors=['type2','type2_cable']
        slug=lambda s:re.sub('[^a-z0-9]+','-',s.lower().replace('+',' plus ')).strip('-')
        rows.append(dict(id=slug(make+' '+model+' '+variant),make=make,model=model,variant=variant,
            category=category,energy=energy,supported_fuels=['PETROL','CNG'] if energy=='CNG' else [energy],
            connectors=connectors,range_km=distance,efficiency=efficiency,source=source,edition=edition))

P=[('Petrol manual','PETROL'),('Petrol automatic','PETROL')]
C=P+[('Factory CNG manual','CNG')]
PD=P+[('Diesel manual','DIESEL'),('Diesel automatic','DIESEL')]
for model,opts in [('Alto K10',C),('S-Presso',C),('Celerio',C),('WagonR',C),('Swift',C),
                   ('Dzire',C),('Brezza',C),('Ertiga',C),('Eeco',[('Petrol manual','PETROL'),('Factory CNG manual','CNG')])]:
    add('Maruti Suzuki',model,opts,'https://www.marutisuzuki.com/arena',edition='India petrol / S-CNG model families')
for model,opts in [('Baleno',C),('Fronx',C),('Grand Vitara',C+[('Strong hybrid petrol e-CVT','PETROL')]),
                   ('XL6',C),('Ignis',P)]:
    add('Maruti Suzuki',model,opts,'https://www.nexaexperience.com/',edition='India model-family powertrains; not every trim')
for model,opts in [('Tiago',C),('Tigor',C),('Punch',C),('Altroz',C+[('Diesel manual','DIESEL')]),
                   ('Nexon',PD+[('Factory iCNG manual','CNG')]),('Harrier',[('Diesel manual','DIESEL'),('Diesel automatic','DIESEL')]),
                   ('Safari',[('Diesel manual','DIESEL'),('Diesel automatic','DIESEL')])]:
    # CNG automatic is offered on Tiago/Tigor; other model families list manual only.
    add('Tata',model,opts,'https://cars.tatamotors.com/',edition='Selected India ICE powertrains')
for model,packs in [('Tiago.ev',[19.2,24]),('Tigor.ev',[26]),('Punch.ev',[25,35]),
                    ('Nexon.ev',[30,40.5,45]),('Curvv.ev',[45,55])]:
    add('Tata',model,[(f'{p:g} kWh electric','ELECTRIC') for p in packs],
        'https://prod-ev.tatamotors.com/support.html',edition='Selected 2023–2025 battery generations')
for model,opts in [('Grand i10 Nios',C),('Aura',C),('Exter',C),('i20',P),('Venue',PD),('Creta',PD),('Verna',P),('Alcazar',PD)]:
    add('Hyundai',model,opts,'https://org3.hyundai.com/in/en/find-a-car')
add('Hyundai','Creta Electric',[('42 kWh electric','ELECTRIC'),('51.4 kWh electric','ELECTRIC')],
    'https://org3.hyundai.com/in/en/find-a-car',edition='2025 battery options')
for model in ['XUV 3XO','XUV700','Scorpio-N','Thar']:
    add('Mahindra',model,PD,'https://auto.mahindra.com/')
add('Mahindra','Bolero',[('Diesel manual','DIESEL')],'https://auto.mahindra.com/')
for model in ['BE 6','XEV 9e']:
    add('Mahindra',model,[('59 kWh electric','ELECTRIC'),('79 kWh electric','ELECTRIC')],
        'https://www.mahindraelectricsuv.com/faq.html',edition='59 / 79 kWh battery families')
for model in ['Seltos','Sonet','Carens']:
    add('Kia',model,PD,'https://www.kia.com/in/our-vehicles/'+model.lower()+'/specs.html')
for model,opts in [('Glanza',C),('Urban Cruiser Taisor',C),('Urban Cruiser Hyryder',C+[('Strong hybrid petrol e-CVT','PETROL')]),
                   ('Innova Hycross', [('2.0 petrol CVT','PETROL'),('2.0 strong hybrid petrol e-CVT','PETROL')]),
                   ('Innova Crysta',[('2.4 diesel manual','DIESEL')]),('Fortuner',PD)]:
    add('Toyota',model,opts,'https://www.toyotabharat.com/',edition='Selected India generations; petrol hybrids are not plug-in EVs')
for model in ['Amaze','City','Elevate']:
    add('Honda Cars',model,[('Petrol manual','PETROL'),('Petrol CVT','PETROL')],
        'https://www.hondacarindia.com/')
add('Honda Cars','City e:HEV',[('Strong hybrid petrol e-CVT','PETROL')],'https://www.hondacarindia.com/')
for model in ['Kwid','Triber','Kiger']:
    add('Renault',model,P,'https://www.renault.co.in/')
add('Nissan','Magnite',[('1.0 petrol manual','PETROL'),('1.0 petrol AMT','PETROL'),('1.0 turbo petrol manual','PETROL'),('1.0 turbo petrol CVT','PETROL')],
    'https://www.nissan.in/latest-news/nissan-magnite-variants.html')
add('Skoda','Kylaq',[('1.0 TSI manual','PETROL'),('1.0 TSI automatic','PETROL')],
    'https://www.skoda-auto.co.in/models/kylaq/kylaq')
for model in ['Kushaq','Slavia']:
    add('Skoda',model,[('1.0 TSI manual','PETROL'),('1.0 TSI automatic','PETROL'),('1.5 TSI DSG','PETROL')],
        'https://www.skoda-auto.co.in/')
for model in ['Taigun','Virtus']:
    add('Volkswagen',model,[('1.0 TSI manual','PETROL'),('1.0 TSI automatic','PETROL'),('1.5 TSI DSG','PETROL')],
        'https://www.volkswagen.co.in/')
for model,opts in [('Hector',P),('Astor',P),('Gloster',[('Diesel automatic','DIESEL')])]:
    add('MG',model,opts,'https://www.mgmotor.co.in/')
for model,packs in [('Comet EV',[17.3]),('ZS EV',[50.3]),('Windsor EV',[38,52.9])]:
    add('MG',model,[(f'{p:g} kWh electric','ELECTRIC') for p in packs],
        'https://www.mgmotor.co.in/vehicles/'+{'Comet EV':'comet-ev-electric-car-in-india','ZS EV':'mg-zs-ev','Windsor EV':'windsor-ev'}[model],
        edition='Selected India battery families')
for model in ['C3','Basalt','Aircross']:
    add('Citroen',model,P,'https://www.citroen.in/')
add('Citroen','eC3',[('29.2 kWh electric','ELECTRIC')],'https://www.citroen.in/ec3')
add('BYD','ATTO 3',[('49.92 kWh electric','ELECTRIC'),('60.48 kWh electric','ELECTRIC')],
    'https://byd-assets.s3.us-east-2.amazonaws.com/production/uploads/Atto3_New_Broucher_2025.pdf',edition='2025 India battery options')
add('Jeep','Compass',[('2.0 diesel manual','DIESEL'),('2.0 diesel automatic','DIESEL')],'https://www.jeep-india.com/')
add('Jeep','Meridian',[('2.0 diesel manual','DIESEL'),('2.0 diesel automatic','DIESEL')],'https://www.jeep-india.com/')

for make,models,url in [
 ('Hero',['Splendor Plus','HF Deluxe','Passion Xtec','Glamour','Xtreme 125R','Xpulse 200 4V'],'https://www.heromotocorp.com/en-in.html'),
 ('Honda Motorcycle',['Activa','Activa 125','Dio','Shine 125','SP125','Unicorn','CB350'],'https://www.honda2wheelersindia.com/'),
 ('TVS',['Jupiter','Jupiter 125','Ntorq 125','Raider 125','Apache RTR 160','Apache RTR 200 4V','Sport'],'https://www.tvsmotor.com/'),
 ('Bajaj',['Platina 100','Pulsar 125','Pulsar N160','Pulsar NS200','Dominar 250','Avenger Cruise 220'],'https://www.bajajauto.com/bikes'),
 ('Royal Enfield',['Classic 350','Hunter 350','Meteor 350','Bullet 350','Himalayan 450','Interceptor 650'],'https://www.royalenfield.com/in/en/motorcycles/'),
 ('Yamaha',['R15 V4','MT-15','FZ-S FI','Fascino 125','RayZR 125','Aerox 155'],'https://www.yamaha-motor-india.com/'),
 ('Suzuki Motorcycle',['Access 125','Burgman Street','Gixxer','Gixxer SF','V-Strom SX'],'https://www.suzukimotorcycle.co.in/'),
 ('KTM',['200 Duke','250 Duke','390 Duke'],'https://www.ktmindia.com/on-road-price')]:
    for model in models:add(make,model,[('Petrol powertrain','PETROL')],url,'Motorcycle / scooter',
        edition='India model family; cosmetic trims share the selected powertrain')
add('Bajaj','Freedom 125',[('Factory CNG + petrol','CNG')],'https://www.bajajauto.com/bikes/freedom-125','Motorcycle / scooter')
for make,model,packs,url in [
 ('Ather','450X',[2.9,3.7],'https://www.atherenergy.com/450x'),
 ('Ather','Rizta',[2.9,3.7],'https://media.atherenergy.com/Ather-Rizta-Spec-Sheet-Oct-24.pdf'),
 ('TVS','iQube',[2.2,3.4,5.3],'https://www.tvsmotor.com/electric-scooters/tvs-iqube'),
 ('Bajaj','Chetak',[3,3.5],'https://www.chetak.com/faqs'),
 ('Ola Electric','S1 Pro',[4],'https://www.olaelectric.com/s1-pro')]:
    add(make,model,[(f'{p:g} kWh electric','ELECTRIC') for p in packs],url,'Motorcycle / scooter',
        'Selected battery generations; proprietary public charging not assumed')

# Explicit trims for popular choices; this is not a Cartesian product of trims/transmissions.
for trim in ['LXi MT','VXi MT','VXi AMT','ZXi MT','ZXi AMT','ZXi+ MT','ZXi+ AMT']:
    add('Maruti Suzuki','Swift',[(trim+' · 1.2 petrol','PETROL')],
        'https://www.marutisuzuki.com/arena/swift',edition='Fourth-generation Swift, 2024 onward')
for trim in ['VXi','ZXi']:
    add('Maruti Suzuki','Swift',[(trim+' S-CNG MT','CNG')],
        'https://www.marutisuzuki.com/arena/swift',edition='Fourth-generation Swift S-CNG')
for trim in ['V','VX','ZX']:
    for transmission in ['MT','CVT']:
        add('Honda Cars','Amaze',[(trim+' '+transmission+' · 1.2 petrol','PETROL')],
            'https://www.hondacarindia.com/honda-amaze/tech-specs',edition='Third-generation Amaze')

assert len({r['id'] for r in rows})==len(rows)
payload=dict(version=1,market='India',reviewed='2026-12-22',
    notice='Original factual selection of India model families and engine/battery variants. Not every year or trim is covered. Sources describe vehicle identities and powertrains. Range and efficiency are editable Octane starting assumptions, not certified mileage, usable battery capacity or guaranteed range. Check your matching generation and handbook. No logos, photos, brochure text or paid dataset are redistributed.',
    planning_defaults=dict(car_petrol_km_per_l=15,car_diesel_km_per_l=17,car_cng_km_per_kg=22,
      car_ev_km_per_kwh=5,two_wheeler_petrol_km_per_l=40,two_wheeler_ev_km_per_kwh=25),vehicles=rows)
path=root/'mobile/assets/vehicles/india.json'
path.parent.mkdir(parents=True,exist_ok=True)
path.write_text(json.dumps(payload,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
print(dict(companies=len({r['make'] for r in rows}),models=len({(r['make'],r['model']) for r in rows}),variants=len(rows)))
