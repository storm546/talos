"""Step-by-step guides for every exercise in Talos's built-in catalogue, in Bulgarian and English.

The text is original Talos writing (see LICENSES-AUDIT.md). Each language holds a setup line, 3-5 steps,
common mistakes, an easier and a harder variation. Technique cues, muscles and equipment live in
exercise_catalogue.py; together they make the full guide. Keys are the catalogue's English names.
Steps and mistakes are separated by '|'. Keep the words everyday: no gym jargon, no medical claims.
"""

GUIDE_FIELDS = ('setup', 'steps', 'mistakes', 'easier', 'harder')
GUIDES = {}


def guide(name_en, en, bg):
    GUIDES[name_en] = {language: {'setup': setup, 'steps': steps.split('|'), 'mistakes': mistakes.split('|'),
                                  'easier': easier, 'harder': harder}
                       for language, (setup, steps, mistakes, easier, harder) in (('en', en), ('bg', bg))}


guide('Back squat', (
    'Set the bar in a rack at upper-chest height. Step under it so it rests on the top of your shoulder blades, below your neck.',
    'Grip the bar a little wider than your shoulders and stand up to lift it off the rack.|Take two small steps back and set your feet about shoulder-width apart.|Breathe in, tighten your belly and sit down between your heels.|Go as low as you can while your back stays flat.|Push the floor away and stand up tall.',
    'Heels lifting off the floor.|Knees falling inwards on the way up.|Back rounding at the bottom.',
    'Goblet squat with a kettlebell held at your chest.',
    'Pause for two seconds at the bottom of each rep.'), (
    'Нагласи лоста на стойката на височина горна част на гърдите. Застани под него така, че да лежи върху горната част на лопатките, под врата.',
    'Хвани лоста малко по-широко от раменете и се изправи, за да го вдигнеш от стойката.|Направи две малки крачки назад и застани със стъпала на ширина на раменете.|Вдишай, стегни корема и седни надолу между петите.|Слез толкова ниско, колкото можеш с прав гръб.|Натисни пода и се изправи докрай.',
    'Петите се отлепят от пода.|Коленете падат навътре при изправяне.|Гърбът се закръгля в долната точка.',
    'Гоблет клякане с пудовка пред гърдите.',
    'Задръж за две секунди в долната точка при всяко повторение.'))

guide('Front squat', (
    'Set the bar in a rack at shoulder height. Step in so the bar sits on the front of your shoulders, close to your throat.',
    'Hold the bar with your fingertips and lift your elbows forward and up.|Stand up, step back and set your feet shoulder-width apart.|Sit straight down while keeping your chest up.|Stand up by pushing through the whole foot.',
    'Elbows dropping so the bar rolls forward.|Leaning far forward so the back takes over.',
    'Goblet squat.',
    'Pause for two seconds at the bottom.'), (
    'Нагласи лоста на стойката на височина на раменете. Застани така, че лостът да лежи върху предната част на раменете, близо до гърлото.',
    'Хвани лоста с върховете на пръстите и вдигни лактите напред и нагоре.|Изправи се, отстъпи назад и застани със стъпала на ширина на раменете.|Седни право надолу, като гърдите остават изправени.|Изправи се с натиск през цялото стъпало.',
    'Лактите падат и лостът се търкаля напред.|Торсът се накланя силно напред.',
    'Гоблет клякане.',
    'Задръж за две секунди в долната точка.'))

guide('Goblet squat', (
    'Hold one kettlebell by the handle with both hands, right against your chest. Stand with feet a little wider than your hips.',
    'Breathe in and tighten your belly.|Sit down between your heels, letting your elbows pass inside your knees.|Keep your chest up and the kettlebell close.|Push through your whole foot to stand up.',
    'Letting the kettlebell drift away from the chest.|Heels lifting at the bottom.',
    'Bodyweight squat to a chair or bench.',
    'Use a heavier kettlebell or pause at the bottom.'), (
    'Хвани една пудовка за дръжката с двете ръце, плътно до гърдите. Застани със стъпала малко по-широко от таза.',
    'Вдишай и стегни корема.|Седни надолу между петите, като лактите минават от вътрешната страна на коленете.|Дръж гърдите изправени и пудовката близо до тялото.|Натисни през цялото стъпало, за да се изправиш.',
    'Пудовката се отдалечава от гърдите.|Петите се отлепят в долната точка.',
    'Клякане без тежест до стол или пейка.',
    'По-тежка пудовка или пауза в долната точка.'))

guide('Bodyweight squat', (
    'Stand with your feet about shoulder-width apart and toes turned slightly out. Hold your arms in front of you for balance.',
    'Breathe in and tighten your belly.|Push your hips back and bend your knees to sit down.|Go as low as you can with heels down and back flat.|Stand up smoothly to the start.',
    'Heels coming off the floor.|Knees falling inwards.|Bouncing out of the bottom.',
    'Sit down to a chair and stand back up.',
    'Hold a dumbbell or kettlebell at your chest (goblet squat).'), (
    'Застани със стъпала на ширина на раменете и пръсти леко навън. Протегни ръце напред за равновесие.',
    'Вдишай и стегни корема.|Изнеси таза назад и сгъни коленете, за да седнеш.|Слез колкото можеш, с пети на пода и прав гръб.|Изправи се плавно до началната позиция.',
    'Петите се отлепят от пода.|Коленете падат навътре.|Отскачане от долната точка.',
    'Сядане на стол и ставане.',
    'Дръж дъмбел или пудовка пред гърдите (гоблет клякане).'))

guide('Deadlift', (
    'Stand with the bar over the middle of your feet, feet about hip-width apart. The bar is on the floor with full-size plates.',
    'Bend down and grip the bar just outside your legs.|Lower your hips until your shins touch the bar and your back is flat.|Breathe in, tighten your belly and pull the slack out of the bar.|Push the floor away and stand up, keeping the bar against your legs.|Lower it the same way, hips back first.',
    'Rounding the back as the bar leaves the floor.|Letting the bar drift away from the legs.|Leaning back at the top.',
    'Trap bar deadlift or a lighter bar raised on blocks.',
    'Pause just below the knees on the way up.'), (
    'Застани така, че лостът да е над средата на стъпалата, със стъпала на ширина на таза. Лостът е на пода с дискове с пълен размер.',
    'Наведи се и хвани лоста точно до външната страна на краката.|Спусни таза, докато пищялите докоснат лоста и гърбът е прав.|Вдишай, стегни корема и обтегни лоста, без още да го вдигаш.|Натисни пода и се изправи, като лостът се плъзга по краката.|Спусни го по същия път, като първо изнесеш таза назад.',
    'Гърбът се закръгля, когато лостът тръгва от пода.|Лостът се отдалечава от краката.|Накланяне назад в горната точка.',
    'Тяга с трап лост или по-лек лост, повдигнат на блокчета.',
    'Задръж за миг точно под коленете при изправянето.'))

guide('Romanian deadlift', (
    'Start standing tall with the bar in your hands at hip height, hands just outside your legs.',
    'Soften your knees a little and keep them still.|Push your hips back so your chest leans forward, sliding the bar down your thighs.|Stop when you feel a strong stretch behind your thighs or your back starts to round.|Squeeze your buttocks and bring your hips forward to stand up.',
    'Bending the knees and turning it into a squat.|Rounding the back to reach lower.',
    'Dumbbell Romanian deadlift with light weights.',
    'Do it on one leg with a dumbbell.'), (
    'Започни изправен с лоста в ръцете на височина на таза, с хват точно до външната страна на краката.',
    'Сгъни леко коленете и ги задръж така.|Изнеси таза назад, така че торсът да се наклони напред, а лостът да се плъзга по бедрата.|Спри, когато усетиш силно разтягане отзад на бедрата или гърбът започне да се закръгля.|Стегни седалището и придвижи таза напред, за да се изправиш.',
    'Коленете се сгъват твърде много и движението става клякане.|Гърбът се закръгля, за да стигнеш по-ниско.',
    'Румънска тяга с леки дъмбели.',
    'Изпълнение на един крак с дъмбел.'))

guide('Leg press', (
    'Sit in the machine with your back and hips against the pad. Place your feet in the middle of the plate, hip-width apart.',
    'Push the plate up and release the safety handles.|Bend your knees and lower the plate towards your chest under control.|Stop before your hips start to lift off the seat.|Push through your whole foot until your legs are almost straight.',
    'Hips curling off the seat at the bottom.|Snapping the knees fully straight at the top.',
    'Use a lighter load and a shorter movement.',
    'Do it one leg at a time.'), (
    'Седни в машината с гръб и таз към облегалката. Постави стъпалата в средата на платформата, на ширина на таза.',
    'Избутай платформата и освободи предпазните дръжки.|Сгъни коленете и спусни платформата контролирано към гърдите.|Спри, преди тазът да започне да се отлепя от седалката.|Натисни през цялото стъпало, докато краката станат почти прави.',
    'Тазът се отлепя от седалката в долната точка.|Рязко изпъване на коленете докрай горе.',
    'По-лека тежест и по-къс път.',
    'Изпълнение с един крак.'))

guide('Dumbbell lunge', (
    'Stand tall with a dumbbell in each hand, arms by your sides, feet hip-width apart.',
    'Take a long step forward with one foot.|Lower your back knee towards the floor, keeping your chest up.|Push through the front foot to step back to the start.|Repeat with the other leg.',
    'Taking a step so short that the front heel lifts.|Front knee falling inwards.',
    'Reverse lunge without weights.',
    'Walking lunges with heavier dumbbells.'), (
    'Застани изправен с по един дъмбел във всяка ръка, ръце покрай тялото, стъпала на ширина на таза.',
    'Направи голяма крачка напред с единия крак.|Спусни задното коляно към пода, като гърдите остават изправени.|Натисни през предното стъпало и се върни в началото.|Повтори с другия крак.',
    'Крачката е твърде къса и предната пета се отлепя.|Предното коляно пада навътре.',
    'Обратен напад без тежест.',
    'Напади в движение с по-тежки дъмбели.'))

guide('Bulgarian split squat', (
    'Stand about one long step in front of a bench, facing away from it. Rest the top of your back foot on the bench.',
    'Hold dumbbells by your sides or keep your hands on your hips.|Lower straight down until your front thigh is about level with the floor.|Keep most of your weight on the front foot.|Push through the front foot to stand back up.',
    'Standing too close to the bench, so the front knee pushes far forward.|Pushing off the back foot instead of the front.',
    'Split squat with both feet on the floor.',
    'Hold heavier dumbbells or slow down the way down.'), (
    'Застани на около една голяма крачка пред пейка, с гръб към нея. Опри горната част на задното стъпало на пейката.',
    'Дръж дъмбели покрай тялото или ръцете на кръста.|Спусни се право надолу, докато предното бедро стане почти успоредно на пода.|Дръж по-голямата част от тежестта на предното стъпало.|Натисни през предното стъпало, за да се изправиш.',
    'Стоиш твърде близо до пейката и предното коляно излиза далеч напред.|Отблъскваш се със задния крак вместо с предния.',
    'Статичен напад с двете стъпала на пода.',
    'По-тежки дъмбели или по-бавно спускане.'))

guide('Hip thrust', (
    'Sit on the floor with your upper back against a bench. Roll a padded bar over your hips and plant your feet flat, knees bent.',
    'Tuck your chin slightly and tighten your belly.|Push through your heels and lift your hips until your body is straight from shoulders to knees.|Squeeze your buttocks for a moment at the top.|Lower your hips slowly to just above the floor.',
    'Arching the lower back to get higher.|Feet so far away that the backs of the thighs do all the work.',
    'Glute bridge on the floor without weight.',
    'Do it on one leg, or add a pause at the top.'), (
    'Седни на пода с горната част на гърба опряна на пейка. Претъркаляй лост с подложка над таза и постави стъпалата на пода със сгънати колене.',
    'Прибери леко брадичката и стегни корема.|Натисни с петите и вдигни таза, докато тялото стане право от раменете до коленете.|Стегни седалището за миг горе.|Спусни таза бавно до малко над пода.',
    'Извиване на кръста, за да стигнеш по-високо.|Стъпалата са твърде далеч и работят предимно задните бедра.',
    'Глутеус мост на пода без тежест.',
    'Изпълнение на един крак или пауза горе.'))

guide('Glute bridge', (
    'Lie on your back with knees bent and feet flat on the floor, hip-width apart. Arms rest by your sides.',
    'Tighten your belly and press your lower back gently into the floor.|Push through your heels and lift your hips until your body is straight from shoulders to knees.|Squeeze your buttocks for one second.|Lower your hips slowly to the floor.',
    'Arching the lower back at the top.|Pushing through the toes instead of the heels.',
    'Make the lift smaller and hold the top for longer.',
    'Single-leg bridge or hip thrust with a bar.'), (
    'Легни по гръб със сгънати колене и стъпала на пода, на ширина на таза. Ръцете са покрай тялото.',
    'Стегни корема и притисни леко кръста към пода.|Натисни с петите и вдигни таза, докато тялото стане право от раменете до коленете.|Стегни седалището за една секунда.|Спусни таза бавно до пода.',
    'Извиване на кръста в горната точка.|Натиск през пръстите вместо през петите.',
    'По-малко повдигане и по-дълго задържане горе.',
    'Мост на един крак или хип тръст с лост.'))

guide('Leg curl', (
    'Set the machine so your knees line up with its pivot point and the pad sits just above your heels.',
    'Hold the handles and keep your hips pressed down.|Bend your knees and pull the pad towards your buttocks.|Pause briefly when your knees are fully bent.|Straighten your legs slowly.',
    'Hips lifting off the pad to finish the rep.|Letting the weight drop on the way back.',
    'Lighter weight and a slower tempo.',
    'Do it one leg at a time.'), (
    'Нагласи машината така, че коленете да са на нивото на оста ѝ, а възглавницата да е точно над петите.',
    'Хвани дръжките и дръж таза притиснат.|Сгъни коленете и придърпай възглавницата към седалището.|Задръж за миг, когато коленете са напълно сгънати.|Изпъни краката бавно.',
    'Тазът се вдига от седалката, за да довършиш повторението.|Тежестта пада при връщането.',
    'По-лека тежест и по-бавно темпо.',
    'Изпълнение с един крак.'))

guide('Leg extension', (
    'Sit with your back against the pad. Line up your knees with the machine pivot and set the pad on the front of your lower shins.',
    'Hold the handles and sit tall.|Straighten your knees to lift the pad.|Pause briefly near the top.|Lower slowly until your knees are bent again.',
    'Swinging the weight up with a jerk.|Lifting the hips off the seat.',
    'Lighter weight and a shorter movement.',
    'Do it one leg at a time with a slow lowering.'), (
    'Седни с гръб към облегалката. Подравни коленете с оста на машината и нагласи възглавницата отпред на долната част на подбедриците.',
    'Хвани дръжките и седни изправен.|Изпъни коленете, за да повдигнеш възглавницата.|Задръж за миг близо до горната точка.|Спусни бавно, докато коленете се сгънат отново.',
    'Рязко замятане на тежестта нагоре.|Тазът се отлепя от седалката.',
    'По-лека тежест и по-къс път.',
    'Изпълнение с един крак и бавно спускане.'))

guide('Calf raise', (
    'Stand with the balls of your feet on a step and heels hanging off the edge. Hold a wall or rail for balance.',
    'Let your heels sink a little below the step.|Rise onto your toes as high as you can.|Pause for one second at the top.|Lower slowly back down.',
    'Bouncing at the bottom.|Rolling onto the outer edges of the feet.',
    'Do it on flat ground.',
    'Do it on one leg or holding a dumbbell.'), (
    'Застани с предната част на стъпалата на стъпало, а петите висят извън ръба. Хвани се за стена или парапет за равновесие.',
    'Остави петите да слязат малко под нивото на стъпалото.|Повдигни се на пръсти колкото можеш по-високо.|Задръж една секунда горе.|Спусни се бавно обратно.',
    'Отскачане в долната точка.|Претъркаляне към външния ръб на стъпалата.',
    'Изпълнение на равен под.',
    'Изпълнение на един крак или с дъмбел.'))

guide('Bench press', (
    'Lie on a flat bench with your eyes under the bar. Feet flat on the floor; pull your shoulders back and down into the bench.',
    'Grip the bar a little wider than your shoulders.|Lift the bar off the rack and hold it over your shoulders with straight arms.|Lower the bar under control to the middle of your chest.|Press it back up to straight arms.',
    'Bouncing the bar off the chest.|Lifting the hips off the bench.|Elbows flared straight out to the sides.',
    'Dumbbell bench press or push-ups.',
    'Pause the bar on your chest for one second.'), (
    'Легни на хоризонтална пейка с очи под лоста. Стъпалата са на пода; изтегли раменете назад и надолу към пейката.',
    'Хвани лоста малко по-широко от раменете.|Вдигни лоста от стойката и го задръж над раменете с прави ръце.|Спусни лоста контролирано до средата на гърдите.|Избутай го обратно до прави ръце.',
    'Отскачане на лоста от гърдите.|Тазът се вдига от пейката.|Лактите са разтворени право встрани.',
    'Лежанка с дъмбели или лицеви опори.',
    'Задръж лоста за една секунда на гърдите.'))

guide('Incline dumbbell press', (
    'Set a bench to a low incline. Sit back with a dumbbell on each thigh, then lie back and bring them to your chest.',
    'Hold the dumbbells beside your upper chest, palms facing forward.|Press them up until your arms are straight above your shoulders.|Lower slowly back to the sides of your chest.|Keep your shoulders pressed into the bench throughout.',
    'Setting the bench so steep that it becomes a shoulder press.|Letting the dumbbells crash together at the top.',
    'Use lighter dumbbells or a flat bench.',
    'Pause at the bottom of each rep.'), (
    'Нагласи пейката на малък наклон. Седни с по един дъмбел на бедрата, после легни назад и ги донеси до гърдите.',
    'Дръж дъмбелите до горната част на гърдите, с длани напред.|Избутай ги нагоре, докато ръцете станат прави над раменете.|Спусни ги бавно отстрани на гърдите.|Дръж раменете притиснати в пейката през цялото време.',
    'Пейката е толкова изправена, че упражнението става раменна преса.|Дъмбелите се удрят един в друг горе.',
    'По-леки дъмбели или хоризонтална пейка.',
    'Пауза в долната точка при всяко повторение.'))

guide('Push-up', (
    'Place your hands on the floor a little wider than your shoulders. Step your feet back so your body forms a straight line.',
    'Tighten your belly and buttocks.|Bend your elbows and lower your chest towards the floor.|Keep your elbows angled back, not straight out to the sides.|Push the floor away until your arms are straight.',
    'Hips sagging towards the floor.|Head dropping before the chest.',
    'Incline push-up with your hands on a bench.',
    'Raise your feet on a bench or slow the way down.'), (
    'Постави длани на пода малко по-широко от раменете. Отстъпи с краката назад, така че тялото да образува права линия.',
    'Стегни корема и седалището.|Сгъни лактите и спусни гърдите към пода.|Дръж лактите насочени назад, не право встрани.|Отблъсни пода, докато ръцете станат прави.',
    'Тазът провисва към пода.|Главата пада преди гърдите.',
    'Лицеви опори с ръце на пейка.',
    'Крака на пейка или по-бавно спускане.'))

guide('Dip', (
    'Grip parallel bars and jump or step up until your arms are straight and you are supported above the bars.',
    'Lean slightly forward and bend your knees if your feet would touch the floor.|Bend your elbows to lower your body.|Stop when your upper arms are about level with the floor, or earlier if your shoulders feel strained.|Push back up to straight arms.',
    'Dropping too low so the shoulders roll forward.|Swinging the legs to get up.',
    'Assisted dip on a machine or with a band.',
    'Weighted dip with a belt or vest.'), (
    'Хвани успоредките и подскочи или стъпи нагоре, докато ръцете станат прави и тялото е над лостовете.',
    'Наклони се леко напред и сгъни коленете, ако краката стигат пода.|Сгъни лактите, за да спуснеш тялото.|Спри, когато горната част на ръцете стане почти успоредна на пода, или по-рано, ако раменете се напрягат.|Избутай се обратно до прави ръце.',
    'Слизане твърде ниско, така че раменете се изместват напред.|Люлеене на краката за изкачване.',
    'Кофички с асистенция на машина или с ластик.',
    'Кофички с тежест на колан или жилетка.'))

guide('Overhead press', (
    'Set the bar in a rack at shoulder height. Grip it just outside your shoulders and step back with feet hip-width apart.',
    'Hold the bar on the front of your shoulders, elbows slightly in front of the bar.|Tighten your belly and buttocks.|Press the bar straight up, moving your head back a little to let it pass.|Finish with the bar over the middle of your feet, then lower it to your shoulders.',
    'Leaning back and arching the lower back.|Pressing the bar forward instead of straight up.',
    'Dumbbell shoulder press seated.',
    'Pause for one second with the bar at your chin on the way up.'), (
    'Нагласи лоста на стойката на височина на раменете. Хвани го точно до външната страна на раменете и отстъпи назад със стъпала на ширина на таза.',
    'Дръж лоста отпред на раменете, с лакти малко пред лоста.|Стегни корема и седалището.|Избутай лоста право нагоре, като отместиш леко главата назад, за да мине.|Завърши с лоста над средата на стъпалата, после го спусни до раменете.',
    'Накланяне назад и извиване на кръста.|Избутване на лоста напред вместо право нагоре.',
    'Раменна преса с дъмбели от седеж.',
    'Задръж за една секунда с лоста на нивото на брадичката при изтласкването.'))

guide('Dumbbell shoulder press', (
    'Sit on a bench with an upright back support, or stand. Hold a dumbbell in each hand at shoulder height, palms forward.',
    'Tighten your belly and keep your back against the pad.|Press the dumbbells up until your arms are straight.|Lower them slowly back to shoulder height.',
    'Arching the lower back away from the pad.|Lowering only halfway.',
    'Machine shoulder press or lighter dumbbells.',
    'Do it standing, or one arm at a time.'), (
    'Седни на пейка с изправена облегалка или застани прав. Дръж по един дъмбел на височина на раменете, длани напред.',
    'Стегни корема и дръж гърба опрян на облегалката.|Избутай дъмбелите нагоре, докато ръцете станат прави.|Спусни ги бавно до височината на раменете.',
    'Кръстът се отлепя от облегалката.|Спускане само до половината.',
    'Раменна преса на машина или по-леки дъмбели.',
    'Изпълнение прав или с една ръка.'))

guide('Lateral raise', (
    'Stand tall with a light dumbbell in each hand by your sides, palms facing in.',
    'Keep a slight bend in your elbows.|Raise your arms out to the sides until your hands reach shoulder height.|Pause briefly at the top.|Lower slowly to your sides.',
    'Swinging the body to lift the weight.|Lifting the shoulders up towards the ears.',
    'Lighter dumbbells, or one arm at a time while holding a support.',
    'Cable lateral raise, or a slower lowering.'), (
    'Застани изправен с по един лек дъмбел във всяка ръка покрай тялото, длани навътре.',
    'Дръж лактите леко сгънати.|Вдигни ръцете встрани, докато дланите стигнат височината на раменете.|Задръж за миг горе.|Спусни бавно покрай тялото.',
    'Люлеене на тялото, за да вдигнеш тежестта.|Повдигане на раменете към ушите.',
    'По-леки дъмбели или една ръка, докато се държиш за опора.',
    'Странично повдигане на скрипец или по-бавно спускане.'))

guide('Triceps pushdown', (
    'Attach a bar or rope to a high pulley. Stand facing it with feet hip-width apart and grip the handle.',
    'Pull your elbows to your sides and keep them there.|Push the handle down until your arms are straight.|Pause briefly at the bottom.|Let the handle come back up slowly until your forearms are level with the floor.',
    'Elbows moving forward and back.|Leaning over the handle to push with body weight.',
    'Lighter weight on the stack.',
    'Overhead cable triceps extension.'), (
    'Закачи лост или въже на горния скрипец. Застани с лице към него, стъпала на ширина на таза, и хвани дръжката.',
    'Прибери лактите до тялото и ги задръж там.|Натисни дръжката надолу, докато ръцете станат прави.|Задръж за миг долу.|Остави дръжката да се върне бавно, докато предмишниците станат успоредни на пода.',
    'Лактите се движат напред-назад.|Надвесване над дръжката, за да натискаш с тежестта на тялото.',
    'По-малка тежест.',
    'Разгъване за трицепс над глава на скрипец.'))

guide('Pull-up', (
    'Hang from a pull-up bar with hands a little wider than your shoulders, palms facing away from you.',
    'Start from straight arms and tighten your belly.|Pull your shoulders down, then pull your elbows towards your ribs.|Lift until your chin is above the bar.|Lower slowly until your arms are straight again.',
    'Swinging or kicking to get up.|Doing only the top half of the movement.',
    'Assisted pull-up on a machine or with a band.',
    'Weighted pull-up.'), (
    'Увисни на лоста с хват малко по-широк от раменете, длани в посока от теб.',
    'Започни от прави ръце и стегни корема.|Издърпай раменете надолу, после придърпай лактите към ребрата.|Изтегли се, докато брадичката мине над лоста.|Спусни се бавно до прави ръце.',
    'Люлеене или ритане с краката, за да се изтеглиш.|Изпълнение само на горната половина от движението.',
    'Набирания с асистенция на машина или с ластик.',
    'Набирания с тежест.'))

guide('Inverted row', (
    'Set a bar at about waist height in a rack or Smith machine. Lie under it and grip it a little wider than your shoulders.',
    'Straighten your body from heels to shoulders, heels on the floor.|Pull your chest up to the bar, leading with your elbows.|Squeeze your shoulder blades together at the top.|Lower slowly to straight arms.',
    'Hips sagging during the pull.|Reaching up with the chin instead of the chest.',
    'Raise the bar higher or bend your knees with feet flat.',
    'Lower the bar or raise your feet on a bench.'), (
    'Нагласи лост на височина на кръста на стойка или Смит машина. Легни под него и го хвани малко по-широко от раменете.',
    'Изпъни тялото от петите до раменете, с пети на пода.|Придърпай гърдите към лоста, като водиш с лактите.|Събери лопатките една към друга горе.|Спусни се бавно до прави ръце.',
    'Тазът провисва по време на придърпването.|Протягане с брадичката вместо с гърдите.',
    'Вдигни лоста по-високо или сгъни коленете със стъпала на пода.',
    'Свали лоста по-ниско или вдигни краката на пейка.'))

guide('Barbell row', (
    'Stand with feet hip-width apart and the bar in your hands. Bend your knees a little and lean forward from the hips until your chest is well forward.',
    'Keep your back flat and let the bar hang below your shoulders.|Pull the bar to your lower ribs, leading with your elbows.|Pause briefly at the top.|Lower the bar slowly to straight arms.',
    'Standing up more with every rep.|Jerking the bar up with the legs and back.',
    'Chest-supported dumbbell row.',
    'Pause the bar against your body for two seconds.'), (
    'Застани със стъпала на ширина на таза и лоста в ръцете. Сгъни леко коленете и се наклони напред от таза, така че гърдите да са добре напред.',
    'Дръж гърба прав и остави лоста да виси под раменете.|Придърпай лоста към долните ребра, като водиш с лактите.|Задръж за миг горе.|Спусни лоста бавно до прави ръце.',
    'Изправяш се все повече с всяко повторение.|Рязко дърпане на лоста с краката и гърба.',
    'Гребане с дъмбели с опора.',
    'Задръж лоста до тялото за две секунди.'))

guide('Dumbbell row', (
    'Put one knee and the same-side hand on a bench. Hold a dumbbell in the other hand with your arm hanging straight.',
    'Keep your back flat and level, like a table.|Pull the dumbbell towards your hip, leading with your elbow.|Pause briefly at the top.|Lower slowly to a straight arm.',
    'Twisting the body to lift the weight.|Pulling to the shoulder instead of the hip.',
    'Lighter dumbbell, or chest-supported row.',
    'Heavier dumbbell with a pause at the top.'), (
    'Опри едното коляно и ръката от същата страна на пейка. Дръж дъмбел в другата ръка, която виси права.',
    'Дръж гърба прав и хоризонтален, като маса.|Придърпай дъмбела към таза, като водиш с лакътя.|Задръж за миг горе.|Спусни бавно до права ръка.',
    'Завъртане на тялото, за да вдигнеш тежестта.|Дърпане към рамото вместо към таза.',
    'По-лек дъмбел или гребане с опора за гърдите.',
    'По-тежък дъмбел с пауза горе.'))

guide('Lat pulldown', (
    'Sit at the machine with your thighs under the pads. Grip the bar a little wider than your shoulders.',
    'Sit tall with a slight lean back.|Pull your shoulders down, then pull the bar to your upper chest.|Pause briefly with the bar near your chest.|Let the bar rise slowly until your arms are straight.',
    'Leaning far back and turning it into a row.|Pulling the bar behind the neck.',
    'Lighter weight on the stack.',
    'Pull-up.'), (
    'Седни на машината с бедрата под възглавниците. Хвани лоста малко по-широко от раменете.',
    'Седни изправен с лек наклон назад.|Издърпай раменете надолу, после придърпай лоста към горната част на гърдите.|Задръж за миг с лоста близо до гърдите.|Остави лоста да се върне бавно, докато ръцете се изпънат.',
    'Силно накланяне назад, така че движението става гребане.|Дърпане на лоста зад врата.',
    'По-малка тежест.',
    'Набирания.'))

guide('Seated cable row', (
    'Sit at the low cable with feet on the platform and knees slightly bent. Hold the handle with straight arms.',
    'Sit tall with your chest up.|Pull the handle to your belly, leading with your elbows.|Squeeze your shoulder blades together.|Let the handle return slowly until your arms are straight.',
    'Rocking the body back and forth.|Shrugging the shoulders up to the ears.',
    'Lighter weight on the stack.',
    'One arm at a time, or a pause at the belly.'), (
    'Седни на долния скрипец със стъпала на платформата и леко сгънати колене. Дръж дръжката с прави ръце.',
    'Седни изправен с изправени гърди.|Придърпай дръжката към корема, като водиш с лактите.|Събери лопатките една към друга.|Остави дръжката да се върне бавно до прави ръце.',
    'Люлеене на тялото напред-назад.|Повдигане на раменете към ушите.',
    'По-малка тежест.',
    'С една ръка или с пауза при корема.'))

guide('Face pull', (
    'Attach a rope to a pulley set at about face height. Hold the ends with palms facing down and step back until your arms are straight.',
    'Stand tall with feet hip-width apart.|Pull the rope towards your face, spreading the ends apart.|Finish with your hands beside your ears and elbows high.|Return slowly to straight arms.',
    'Leaning back to pull with body weight.|Letting the elbows drop below the hands.',
    'Use a resistance band tied to a post.',
    'Pause for two seconds at the face.'), (
    'Закачи въже на скрипец на височина на лицето. Хвани краищата с длани надолу и отстъпи, докато ръцете се изпънат.',
    'Застани изправен със стъпала на ширина на таза.|Придърпай въжето към лицето, като разтваряш краищата.|Завърши с длани до ушите и високо вдигнати лакти.|Върни бавно до прави ръце.',
    'Накланяне назад, за да дърпаш с тежестта на тялото.|Лактите падат под дланите.',
    'Използвай ластик, вързан за стълб.',
    'Задръж две секунди при лицето.'))

guide('Dumbbell curl', (
    'Stand tall with a dumbbell in each hand, arms by your sides, palms facing forward.',
    'Keep your elbows close to your sides.|Bend your elbows and lift the dumbbells towards your shoulders.|Squeeze briefly at the top.|Lower slowly until your arms are straight.',
    'Swinging the body to lift the weight.|Elbows drifting forward.',
    'Lighter dumbbells, or sit with your back supported.',
    'Slow the lowering to three seconds.'), (
    'Застани изправен с по един дъмбел във всяка ръка, ръце покрай тялото, длани напред.',
    'Дръж лактите близо до тялото.|Сгъни лактите и вдигни дъмбелите към раменете.|Стегни за миг горе.|Спусни бавно до прави ръце.',
    'Люлеене на тялото, за да вдигнеш тежестта.|Лактите излизат напред.',
    'По-леки дъмбели или седнал с опора за гърба.',
    'Спускане за три секунди.'))

guide('Plank', (
    'Place your forearms on the floor with elbows under your shoulders. Step your feet back so your body forms a straight line.',
    'Tighten your belly as if someone were about to poke it.|Squeeze your buttocks and keep your hips level.|Breathe calmly and hold the position.|Stop when you can no longer keep the line.',
    'Hips sagging towards the floor.|Hips raised high like a tent.|Holding your breath.',
    'Plank on your knees, or with hands on a bench.',
    'Lift one foot or one arm off the floor.'), (
    'Постави предмишниците на пода с лакти под раменете. Отстъпи с краката назад, така че тялото да образува права линия.',
    'Стегни корема, все едно очакваш лек удар.|Стегни седалището и дръж таза на едно ниво.|Дишай спокойно и задръж позицията.|Спри, когато вече не можеш да задържиш правата линия.',
    'Тазът провисва към пода.|Тазът е вдигнат високо като палатка.|Задържане на дъха.',
    'Планк на колене или с ръце на пейка.',
    'Вдигни единия крак или едната ръка от пода.'))

guide('Hanging leg raise', (
    'Hang from a pull-up bar with hands shoulder-width apart and arms straight.',
    'Tighten your belly and stop any swinging.|Lift your legs in front of you, bending the knees if needed.|Curl your hips slightly up at the top.|Lower your legs slowly without swinging.',
    'Swinging to throw the legs up.|Dropping the legs quickly.',
    'Bent-knee raises, or lying leg raises on the floor.',
    'Keep the legs straight and lift them to the bar.'), (
    'Увисни на лост за набиране с хват на ширина на раменете и прави ръце.',
    'Стегни корема и спри всяко люлеене.|Вдигни краката пред себе си, като сгъваш коленете при нужда.|Подвий леко таза нагоре в горната точка.|Спусни краката бавно, без да се люлееш.',
    'Люлеене, за да замяташ краката нагоре.|Бързо пускане на краката.',
    'Повдигане със сгънати колене или повдигане на крака легнал на пода.',
    'Прави крака, вдигнати до лоста.'))

guide('Ankle mobility', (
    'Kneel facing a wall in a half-kneeling position, front foot about a hand length from the wall.',
    'Keep your front heel flat on the floor.|Slowly push your front knee forward towards the wall, over your toes.|Hold for two to three seconds, then come back.|Repeat on both sides.',
    'Letting the heel lift.|Letting the knee fall inwards.',
    'Move the foot closer to the wall.',
    'Move the foot further from the wall.'), (
    'Застани на едно коляно с лице към стена, с предното стъпало на около една длан от стената.',
    'Дръж предната пета на пода.|Придвижи бавно предното коляно напред към стената, над пръстите.|Задръж две-три секунди и се върни.|Повтори от двете страни.',
    'Петата се отлепя.|Коляното пада навътре.',
    'Приближи стъпалото до стената.',
    'Отдалечи стъпалото от стената.'))

guide('Easy run', (
    'Wear comfortable running shoes and pick a flat, safe route. Warm up with a few minutes of brisk walking.',
    'Start at a pace where you can still talk in full sentences.|Take short, light steps with your feet landing under your body.|Keep your arms relaxed and bent at about a right angle.|Finish with a few minutes of walking.',
    'Starting too fast and stopping out of breath.|Long strides that land hard on the heel far in front of you.',
    'Alternate one minute of running with one minute of walking.',
    'Run for longer at the same easy pace.'), (
    'Обуй удобни маратонки и избери равен и безопасен маршрут. Загрей с няколко минути бързо ходене.',
    'Започни с темпо, при което още можеш да говориш с цели изречения.|Прави къси и леки крачки, като стъпалата стъпват под тялото.|Дръж ръцете отпуснати и сгънати под прав ъгъл.|Завърши с няколко минути ходене.',
    'Твърде бърз старт и спиране без дъх.|Дълги крачки с твърдо стъпване на петата далеч пред тялото.',
    'Редувай минута бягане с минута ходене.',
    'Бягай по-дълго със същото леко темпо.'))

guide('Jump rope', (
    'Stand on the middle of the rope; the handles should reach about your armpits. Use a flat surface with room around you.',
    'Hold the handles by your hips with elbows close to your body.|Turn the rope with your wrists, not your whole arms.|Jump just high enough for the rope to pass, landing softly on the balls of your feet.|Keep a steady rhythm and rest when you trip.',
    'Jumping too high.|Big arm circles that tire you fast.',
    'Step over the rope one foot at a time, or jump without a rope.',
    'Alternate feet like running, or jump faster.'), (
    'Стъпи в средата на въжето; дръжките трябва да стигат около мишниците. Използвай равна повърхност с място около теб.',
    'Дръж дръжките до таза, с лакти близо до тялото.|Въртиш въжето с китките, не с цели ръце.|Подскачай колкото да мине въжето и стъпвай меко на предната част на стъпалата.|Поддържай равен ритъм и почивай, когато се спънеш.',
    'Твърде високи подскоци.|Големи кръгове с ръцете, които бързо уморяват.',
    'Прекрачване на въжето с един крак наведнъж или подскоци без въже.',
    'Редувай краката като при бягане или скачай по-бързо.'))

guide('Rowing machine', (
    'Sit on the seat and strap your feet in so the strap crosses the widest part of the foot. Hold the handle with straight arms.',
    'Push with your legs first.|As your legs straighten, lean back slightly and pull the handle to your lower ribs.|Return in the reverse order: arms forward, lean forward, then bend the knees.|Keep a smooth, steady rhythm.',
    'Pulling with the arms before the legs push.|Bending the knees before the hands pass them on the way back.',
    'Row slower with less force.',
    'Row harder intervals, for example one minute hard, one minute easy.'), (
    'Седни на седалката и закопчай стъпалата така, че каишката да минава през най-широката част на стъпалото. Дръж дръжката с прави ръце.',
    'Първо отблъсни с краката.|Когато краката се изпънат, наклони се леко назад и придърпай дръжката към долните ребра.|Върни се в обратен ред: ръце напред, наклон напред, после сгъване на коленете.|Поддържай плавен и равен ритъм.',
    'Дърпане с ръцете, преди краката да отблъснат.|Сгъване на коленете, преди дланите да ги подминат при връщането.',
    'Гребане по-бавно и с по-малко сила.',
    'По-силни интервали, например минута силно и минута леко.'))

guide('Smith machine squat', (
    'Set the bar of the Smith machine at upper-chest height. Step under it so it rests on the top of your shoulder blades.',
    'Place your feet slightly in front of the bar, shoulder-width apart.|Unhook the bar by turning it.|Sit down between your heels while your back stays flat.|Push through your whole foot to stand up, then hook the bar again at the end.',
    'Feet too far forward so you lean back against the bar.|Forgetting to set the safety stops.',
    'Bodyweight squat or goblet squat.',
    'Pause at the bottom, or use a heavier load.'), (
    'Нагласи лоста на Смит машината на височина горна част на гърдите. Застани под него така, че да лежи върху горната част на лопатките.',
    'Постави стъпалата леко пред лоста, на ширина на раменете.|Освободи лоста, като го завъртиш.|Седни надолу между петите с прав гръб.|Натисни през цялото стъпало, за да се изправиш, и накрая закачи лоста отново.',
    'Стъпалата са твърде напред и се облягаш назад на лоста.|Забравени предпазни ограничители.',
    'Клякане без тежест или гоблет клякане.',
    'Пауза в долната точка или по-голяма тежест.'))

guide('Trap bar deadlift', (
    'Step into the middle of the trap bar with feet hip-width apart. The handles sit beside your feet.',
    'Bend down and grip the handles in the middle.|Lower your hips until your back is flat and your chest is up.|Breathe in, tighten your belly and push the floor away to stand up.|Lower the bar the same way, under control.',
    'Rounding the back at the start.|Bouncing the plates off the floor between reps.',
    'Use the raised handles or lighter plates.',
    'Pause just above the floor before each lift.'), (
    'Влез в средата на трап лоста със стъпала на ширина на таза. Дръжките са до стъпалата.',
    'Наведи се и хвани дръжките по средата.|Спусни таза, докато гърбът е прав, а гърдите изправени.|Вдишай, стегни корема и натисни пода, за да се изправиш.|Спусни лоста по същия начин, контролирано.',
    'Гърбът се закръгля в началото.|Отскачане на дисковете от пода между повторенията.',
    'Използвай високите дръжки или по-леки дискове.',
    'Задръж за миг малко над пода преди всяко вдигане.'))

guide('Dumbbell Romanian deadlift', (
    'Stand tall with a dumbbell in each hand in front of your thighs, feet hip-width apart.',
    'Soften your knees a little and keep them still.|Push your hips back, sliding the dumbbells down the front of your legs.|Stop when you feel a strong stretch behind your thighs or your back starts to round.|Squeeze your buttocks and bring your hips forward to stand up.',
    'Rounding the back to reach lower.|Letting the dumbbells swing away from the legs.',
    'Lighter dumbbells and a shorter movement.',
    'Single-leg version with one dumbbell.'), (
    'Застани изправен с по един дъмбел пред бедрата, стъпала на ширина на таза.',
    'Сгъни леко коленете и ги задръж така.|Изнеси таза назад, като плъзгаш дъмбелите по предната страна на краката.|Спри, когато усетиш силно разтягане отзад на бедрата или гърбът започне да се закръгля.|Стегни седалището и придвижи таза напред, за да се изправиш.',
    'Гърбът се закръгля, за да стигнеш по-ниско.|Дъмбелите се отдалечават от краката.',
    'По-леки дъмбели и по-къс път.',
    'Изпълнение на един крак с един дъмбел.'))

guide('Reverse lunge', (
    'Stand tall with feet hip-width apart and hands on your hips.',
    'Take a long step backwards with one foot.|Lower your back knee towards the floor while the front shin stays nearly upright.|Push through the front foot to bring the back foot forward to the start.|Repeat with the other leg.',
    'Front knee falling inwards.|Letting the back knee slam into the floor.',
    'Hold a wall or chair for balance and make the step shorter.',
    'Hold dumbbells, or step back from a low step.'), (
    'Застани изправен със стъпала на ширина на таза и ръце на кръста.',
    'Направи голяма крачка назад с единия крак.|Спусни задното коляно към пода, като предният пищял остава почти вертикален.|Натисни през предното стъпало и върни задния крак напред до началото.|Повтори с другия крак.',
    'Предното коляно пада навътре.|Задното коляно се удря в пода.',
    'Хвани се за стена или стол и направи по-къса крачка.',
    'С дъмбели или с крачка назад от ниско стъпало.'))

guide('Step-up', (
    'Stand facing a sturdy bench or box about knee height. Place one whole foot on top.',
    'Lean slightly forward over the top foot.|Push through the top foot to stand up on the bench.|Bring the other foot up only to touch, then step back down slowly.|Do all reps on one side, then switch.',
    'Pushing off hard with the bottom foot.|Top knee falling inwards.',
    'Use a lower step.',
    'Hold dumbbells or use a higher box.'), (
    'Застани с лице към стабилна пейка или кутия на височина около коляното. Постави цялото стъпало на единия крак отгоре.',
    'Наклони се леко напред над горното стъпало.|Натисни през горното стъпало и се изправи на пейката.|Донеси другия крак само до докосване и слез бавно.|Направи всички повторения от едната страна, после смени.',
    'Силно отблъскване с долния крак.|Горното коляно пада навътре.',
    'По-ниско стъпало.',
    'С дъмбели или по-висока кутия.'))

guide('Kettlebell swing', (
    'Stand with feet a little wider than your hips and a kettlebell on the floor about a foot in front of you.',
    'Bend at the hips with a flat back and grip the handle with both hands.|Pull the kettlebell back between your thighs like passing a ball.|Snap your hips forward and stand tall so the kettlebell floats up to chest height.|Let it swing back down and bend at the hips again to meet it.',
    'Squatting down instead of pushing the hips back.|Lifting the kettlebell with the arms.|Leaning back at the top.',
    'Practise the hip movement with no weight, or use a lighter kettlebell.',
    'Heavier kettlebell, or one-hand swings.'), (
    'Застани със стъпала малко по-широко от таза и пудовка на пода на около една стъпка пред теб.',
    'Наведи се от таза с прав гръб и хвани дръжката с двете ръце.|Изтегли пудовката назад между бедрата, като при подаване на топка.|Изтласкай рязко таза напред и се изправи, така че пудовката да полети до височина на гърдите.|Остави я да се върне и отново се наведи от таза, за да я посрещнеш.',
    'Клякане вместо изнасяне на таза назад.|Вдигане на пудовката с ръцете.|Накланяне назад в горната точка.',
    'Упражни движението на таза без тежест или с по-лека пудовка.',
    'По-тежка пудовка или суинг с една ръка.'))

guide('Seated calf raise', (
    'Sit at the machine with the balls of your feet on the platform and the pad resting on your thighs just above the knees.',
    'Lift the pad and release the safety lever.|Let your heels sink as low as is comfortable.|Rise onto your toes as high as you can.|Pause for one second at the top, then lower slowly.',
    'Bouncing at the bottom.|Moving only a few centimetres.',
    'Lighter weight.',
    'Pause for two seconds at the bottom and top.'), (
    'Седни на машината с предната част на стъпалата на платформата и възглавницата върху бедрата, точно над коленете.',
    'Повдигни възглавницата и освободи предпазния лост.|Остави петите да слязат колкото е удобно.|Повдигни се на пръсти колкото можеш по-високо.|Задръж една секунда горе и спусни бавно.',
    'Отскачане в долната точка.|Движение само с няколко сантиметра.',
    'По-малка тежест.',
    'Задръж по две секунди долу и горе.'))

guide('Machine calf raise', (
    'Stand in the machine with the pads on your shoulders and the balls of your feet on the edge of the platform.',
    'Stand up straight to lift the weight.|Let your heels sink below the platform.|Rise onto your toes as high as you can.|Pause briefly, then lower slowly.',
    'Bending the knees to help.|Bouncing at the bottom.',
    'Calf raise on a step with body weight.',
    'Pause at the top and bottom, or do one leg at a time.'), (
    'Застани в машината с възглавниците на раменете и предната част на стъпалата на ръба на платформата.',
    'Изправи се, за да повдигнеш тежестта.|Остави петите да слязат под платформата.|Повдигни се на пръсти колкото можеш по-високо.|Задръж за миг и спусни бавно.',
    'Сгъване на коленете за помощ.|Отскачане в долната точка.',
    'Повдигане на пръсти на стъпало със собствено тегло.',
    'Пауза горе и долу или с един крак.'))

guide('Machine hip adduction', (
    'Sit in the machine with your back against the pad and the pads on the inside of your knees. Set a comfortable starting width.',
    'Hold the handles and sit tall.|Squeeze your legs together until the pads meet.|Pause briefly.|Let your legs open slowly back to the start.',
    'Starting with the legs pulled too wide.|Letting the weight slam back.',
    'Lighter weight and a narrower start.',
    'Pause for two seconds with the pads together.'), (
    'Седни в машината с гръб към облегалката и възглавниците от вътрешната страна на коленете. Нагласи удобна начална ширина.',
    'Хвани дръжките и седни изправен.|Събери краката, докато възглавниците се допрат.|Задръж за миг.|Остави краката бавно да се разтворят до началото.',
    'Твърде широко начално разтваряне.|Тежестта се удря при връщането.',
    'По-малка тежест и по-тясно начало.',
    'Задръж две секунди със събрани възглавници.'))

guide('Machine hip abduction', (
    'Sit in the machine with your back against the pad and the pads on the outside of your knees.',
    'Hold the handles and sit tall.|Push your knees outwards as far as is comfortable.|Pause briefly.|Let your legs come back together slowly.',
    'Rocking the body to push the pads.|Letting the weight slam back.',
    'Lighter weight.',
    'Lateral band walk, or a longer pause when the legs are open.'), (
    'Седни в машината с гръб към облегалката и възглавниците от външната страна на коленете.',
    'Хвани дръжките и седни изправен.|Разтвори коленете навън колкото е удобно.|Задръж за миг.|Събери краката бавно обратно.',
    'Люлеене на тялото, за да избуташ възглавниците.|Тежестта се удря при връщането.',
    'По-малка тежест.',
    'Странични стъпки с ластик или по-дълга пауза с разтворени крака.'))

guide('Lateral band walk', (
    'Put a mini band around your legs just above the knees or around the ankles. Stand with feet hip-width apart and knees slightly bent.',
    'Keep the band tight and your chest up.|Step sideways with one foot.|Follow with the other foot without letting the feet touch.|Take the same number of steps back the other way.',
    'Letting the knees fall inwards.|Rocking the upper body from side to side.',
    'Use a lighter band, or place it above the knees.',
    'Use a stronger band around the ankles, or bend the knees more.'), (
    'Сложи малък ластик около краката точно над коленете или около глезените. Застани със стъпала на ширина на таза и леко сгънати колене.',
    'Дръж ластика опънат и гърдите изправени.|Направи крачка встрани с единия крак.|Последвай с другия, без стъпалата да се допират.|Направи същия брой крачки обратно в другата посока.',
    'Коленете падат навътре.|Люлеене на горната част на тялото встрани.',
    'По-лек ластик или над коленете.',
    'По-силен ластик около глезените или по-сгънати колене.'))

guide('Cable kickback', (
    'Attach an ankle strap to a low pulley and fasten it around one ankle. Face the machine and hold it for support.',
    'Lean forward slightly and tighten your belly.|Push the strapped leg straight back, squeezing your buttocks.|Stop before your lower back arches.|Bring the leg forward slowly. Do all reps, then switch legs.',
    'Arching the lower back to lift the leg higher.|Swinging the leg with momentum.',
    'Lighter weight, or kickback on hands and knees without a cable.',
    'Pause for two seconds with the leg back.'), (
    'Закачи каишка за глезен на долния скрипец и я закопчай около единия глезен. Застани с лице към машината и се хвани за нея.',
    'Наклони се леко напред и стегни корема.|Избутай крака с каишката право назад, като стягаш седалището.|Спри, преди кръстът да се извие.|Върни крака бавно напред. Направи всички повторения и смени крака.',
    'Извиване на кръста, за да вдигнеш крака по-високо.|Замятане на крака с инерция.',
    'По-малка тежест или разгъване назад на колене и длани без скрипец.',
    'Задръж две секунди с крака назад.'))

guide('Dumbbell bench press', (
    'Sit on a flat bench with a dumbbell on each thigh. Lie back and bring the dumbbells to the sides of your chest.',
    'Plant your feet and pull your shoulders back into the bench.|Press the dumbbells up until your arms are straight over your chest.|Lower them slowly to the sides of your chest.|At the end, bring them to your thighs and sit up.',
    'Dropping the dumbbells to the floor from a lying position.|Elbows flared straight out to the sides.',
    'Lighter dumbbells or push-ups.',
    'Pause at the bottom, or press one arm at a time.'), (
    'Седни на хоризонтална пейка с по един дъмбел на бедрата. Легни назад и донеси дъмбелите отстрани на гърдите.',
    'Стъпи стабилно и изтегли раменете назад към пейката.|Избутай дъмбелите нагоре, докато ръцете станат прави над гърдите.|Спусни ги бавно отстрани на гърдите.|Накрая ги донеси на бедрата и седни.',
    'Пускане на дъмбелите на пода от легнало положение.|Лактите са разтворени право встрани.',
    'По-леки дъмбели или лицеви опори.',
    'Пауза в долната точка или с една ръка.'))

guide('Close-grip bench press', (
    'Lie on a flat bench with your eyes under the bar. Grip the bar about shoulder-width apart.',
    'Lift the bar off the rack and hold it over your shoulders.|Lower it to your lower chest, keeping your elbows close to your body.|Touch lightly, then press back up to straight arms.',
    'Gripping so narrow that the wrists bend.|Elbows flaring out to the sides.',
    'Lighter weight, or push-ups with hands close together.',
    'Pause on the chest for one second.'), (
    'Легни на хоризонтална пейка с очи под лоста. Хвани лоста на ширина на раменете.',
    'Вдигни лоста от стойката и го задръж над раменете.|Спусни го към долната част на гърдите, като лактите остават близо до тялото.|Докосни леко и избутай обратно до прави ръце.',
    'Толкова тесен хват, че китките се огъват.|Лактите се разтварят встрани.',
    'По-малка тежест или лицеви опори с близко поставени ръце.',
    'Задръж за една секунда на гърдите.'))

guide('Machine chest press', (
    'Sit in the machine with your back against the pad. Set the seat so the handles are level with the middle of your chest.',
    'Grip the handles and pull your shoulders back.|Press the handles forward until your arms are almost straight.|Let them return slowly until you feel a light stretch in your chest.',
    'Shoulders rolling forward at the end of the press.|Letting the weight stack slam.',
    'Lighter weight.',
    'Slow the return to three seconds, or press one arm at a time.'), (
    'Седни в машината с гръб към облегалката. Нагласи седалката така, че дръжките да са на нивото на средата на гърдите.',
    'Хвани дръжките и изтегли раменете назад.|Избутай дръжките напред, докато ръцете станат почти прави.|Остави ги да се върнат бавно, докато усетиш леко разтягане в гърдите.',
    'Раменете излизат напред в края на изтласкването.|Тежестите се удрят една в друга.',
    'По-малка тежест.',
    'Връщане за три секунди или с една ръка.'))

guide('Pec deck fly', (
    'Sit with your back against the pad. Set the seat so the handles are at chest height.',
    'Hold the handles with a slight bend in your elbows.|Bring your hands together in front of your chest in a wide arc.|Pause briefly.|Open your arms slowly until you feel a light stretch in your chest.',
    'Letting the arms go far behind the body.|Pushing with the hands instead of hugging with the arms.',
    'Lighter weight and a smaller opening.',
    'Pause for two seconds with the hands together.'), (
    'Седни с гръб към облегалката. Нагласи седалката така, че дръжките да са на височина на гърдите.',
    'Хвани дръжките с леко сгънати лакти.|Събери ръцете пред гърдите в широка дъга.|Задръж за миг.|Разтвори ръцете бавно, докато усетиш леко разтягане в гърдите.',
    'Ръцете отиват твърде далеч зад тялото.|Бутане с дланите вместо прегръщане с ръцете.',
    'По-малка тежест и по-малко разтваряне.',
    'Задръж две секунди със събрани ръце.'))

guide('Cable fly', (
    'Set both pulleys at about shoulder height and hold one handle in each hand. Step forward into a split stance.',
    'Lean forward a little with a slight bend in your elbows.|Bring your hands together in front of your chest in a wide arc.|Pause briefly.|Let your arms open slowly until you feel a light stretch in your chest.',
    'Straightening and bending the elbows, turning it into a press.|Letting the cables pull the arms far back.',
    'Lighter weight on both stacks.',
    'One arm at a time, or a longer pause.'), (
    'Нагласи двата скрипеца на височина на раменете и хвани по една дръжка във всяка ръка. Направи крачка напред в разкрач.',
    'Наклони се леко напред с леко сгънати лакти.|Събери ръцете пред гърдите в широка дъга.|Задръж за миг.|Остави ръцете бавно да се разтворят, докато усетиш леко разтягане в гърдите.',
    'Сгъване и разгъване на лактите, така че движението става преса.|Скрипците изтеглят ръцете твърде назад.',
    'По-малка тежест от двете страни.',
    'С една ръка или по-дълга пауза.'))

guide('Incline push-up', (
    'Place your hands on a stable bench or table a little wider than your shoulders. Step back so your body forms a straight line.',
    'Tighten your belly and buttocks.|Bend your elbows to lower your chest to the edge.|Push away until your arms are straight.',
    'Hips sagging.|Using a surface that can slide or tip.',
    'Use a higher surface, such as a wall.',
    'Use a lower surface, then move to push-ups on the floor.'), (
    'Постави длани на стабилна пейка или маса, малко по-широко от раменете. Отстъпи назад, така че тялото да образува права линия.',
    'Стегни корема и седалището.|Сгъни лактите и спусни гърдите до ръба.|Отблъсни се, докато ръцете станат прави.',
    'Тазът провисва.|Повърхност, която може да се плъзне или прекатури.',
    'По-висока опора, например стена.',
    'По-ниска опора, после лицеви опори на пода.'))

guide('Assisted dip', (
    'Choose the assistance weight on the machine: more weight means more help. Kneel or stand on the pad and grip the bars.',
    'Start with straight arms, supported above the bars.|Bend your elbows to lower your body.|Stop when your upper arms are about level with the floor.|Push back up to straight arms.',
    'Choosing so little help that the reps become jerky.|Stepping off the pad suddenly, letting it spring up.',
    'Add more assistance.',
    'Reduce the assistance, then move to dips.'), (
    'Избери помощната тежест на машината: повече тежест означава повече помощ. Застани на колене или прав на опората и хвани дръжките.',
    'Започни с прави ръце над дръжките.|Сгъни лактите, за да спуснеш тялото.|Спри, когато горната част на ръцете стане почти успоредна на пода.|Избутай се обратно до прави ръце.',
    'Толкова малка помощ, че повторенията стават резки.|Рязко слизане от опората, така че тя отскача нагоре.',
    'Добави повече помощ.',
    'Намали помощта и после премини към кофички.'))

guide('Weighted dip', (
    'Fasten a weight to a dip belt or wear a weighted vest. Grip parallel bars and lift yourself to straight arms.',
    'Let the weight hang still before you start.|Lean slightly forward and bend your elbows to lower your body.|Stop when your upper arms are about level with the floor.|Push back up to straight arms.',
    'Letting the weight swing.|Going deeper than without weight.',
    'Dip with body weight only.',
    'Add weight in small steps.'), (
    'Закачи тежест на колан за кофички или облечи жилетка с тежест. Хвани успоредките и се повдигни до прави ръце.',
    'Изчакай тежестта да спре да се люлее, преди да започнеш.|Наклони се леко напред и сгъни лактите, за да спуснеш тялото.|Спри, когато горната част на ръцете стане почти успоредна на пода.|Избутай се обратно до прави ръце.',
    'Тежестта се люлее.|Слизане по-ниско, отколкото без тежест.',
    'Кофички само със собствено тегло.',
    'Добавяй тежест на малки стъпки.'))

guide('Chin-up', (
    'Hang from a pull-up bar with hands shoulder-width apart, palms facing you.',
    'Start from straight arms and tighten your belly.|Pull your shoulders down, then pull your elbows towards your ribs.|Lift until your chin is above the bar.|Lower slowly to straight arms.',
    'Swinging or kicking to get up.|Stopping halfway on the way down.',
    'Assisted pull-up, or jump up and lower slowly.',
    'Hold a weight between your feet or on a belt.'), (
    'Увисни на лоста с хват на ширина на раменете, длани към теб.',
    'Започни от прави ръце и стегни корема.|Издърпай раменете надолу, после придърпай лактите към ребрата.|Изтегли се, докато брадичката мине над лоста.|Спусни се бавно до прави ръце.',
    'Люлеене или ритане, за да се изтеглиш.|Спиране по средата при спускането.',
    'Набирания с асистенция или подскок нагоре и бавно спускане.',
    'Тежест между стъпалата или на колан.'))

guide('Assisted pull-up', (
    'Choose the assistance weight on the machine: more weight means more help. Kneel or stand on the pad and grip the handles above you.',
    'Start from straight arms.|Pull your elbows down towards your ribs until your chin passes the handles.|Lower slowly until your arms are straight.',
    'Choosing so much help that the reps take no effort.|Pulling with the head and neck.',
    'Add more assistance.',
    'Reduce the assistance step by step, then try pull-ups.'), (
    'Избери помощната тежест на машината: повече тежест означава повече помощ. Застани на колене или прав на опората и хвани дръжките над теб.',
    'Започни от прави ръце.|Придърпай лактите надолу към ребрата, докато брадичката мине дръжките.|Спусни се бавно до прави ръце.',
    'Толкова голяма помощ, че повторенията не изискват усилие.|Дърпане с главата и врата.',
    'Добави повече помощ.',
    'Намалявай помощта постепенно и после опитай набирания.'))

guide('Weighted pull-up', (
    'Fasten a weight to a belt or wear a weighted vest. Hang from the bar with hands a little wider than your shoulders.',
    'Wait for the weight to stop swinging.|Pull your elbows down towards your ribs until your chin is above the bar.|Lower slowly to straight arms.',
    'Kicking the legs to get up.|Cutting the reps short at the bottom.',
    'Pull-up with body weight only.',
    'Add weight in small steps.'), (
    'Закачи тежест на колан или облечи жилетка с тежест. Увисни на лоста с хват малко по-широк от раменете.',
    'Изчакай тежестта да спре да се люлее.|Придърпай лактите надолу към ребрата, докато брадичката мине над лоста.|Спусни се бавно до прави ръце.',
    'Ритане с краката, за да се изтеглиш.|Непълно спускане долу.',
    'Набирания само със собствено тегло.',
    'Добавяй тежест на малки стъпки.'))

guide('Chest-supported dumbbell row', (
    'Set a bench to a low incline. Lie face down on it with your chest on the pad and a dumbbell in each hand.',
    'Let your arms hang straight down.|Pull the dumbbells towards your hips, leading with your elbows.|Squeeze your shoulder blades together at the top.|Lower slowly to straight arms.',
    'Lifting the chest off the bench.|Shrugging the shoulders up to the ears.',
    'Lighter dumbbells.',
    'Pause for two seconds at the top.'), (
    'Нагласи пейката на малък наклон. Легни по корем с гърди на облегалката и по един дъмбел във всяка ръка.',
    'Остави ръцете да висят право надолу.|Придърпай дъмбелите към таза, като водиш с лактите.|Събери лопатките една към друга горе.|Спусни бавно до прави ръце.',
    'Гърдите се отлепят от пейката.|Повдигане на раменете към ушите.',
    'По-леки дъмбели.',
    'Задръж две секунди горе.'))

guide('Machine row', (
    'Sit at the machine with your chest against the pad. Set the seat so the handles are level with your lower chest.',
    'Grip the handles with straight arms.|Pull the handles towards your body, leading with your elbows.|Squeeze your shoulder blades together.|Let the handles go forward slowly until your arms are straight.',
    'Leaning back off the pad to move more weight.|Jerking the handles.',
    'Lighter weight.',
    'One arm at a time, or a pause at the end of each pull.'), (
    'Седни на машината с гърди към облегалката. Нагласи седалката така, че дръжките да са на нивото на долната част на гърдите.',
    'Хвани дръжките с прави ръце.|Придърпай дръжките към тялото, като водиш с лактите.|Събери лопатките една към друга.|Остави дръжките бавно да се върнат, докато ръцете се изпънат.',
    'Отлепяне от облегалката назад, за да преместиш повече тежест.|Рязко дърпане на дръжките.',
    'По-малка тежест.',
    'С една ръка или с пауза в края на всяко придърпване.'))

guide('Straight-arm cable pulldown', (
    'Attach a bar or rope to a high pulley. Stand facing it, step back a little and lean forward slightly from the hips.',
    'Hold the handle at eye height with almost straight arms.|Sweep the handle down in an arc towards your thighs.|Pause briefly.|Let the handle rise slowly back to eye height.',
    'Bending the elbows so it becomes a pushdown.|Rocking the body to move the weight.',
    'Lighter weight.',
    'Pause for two seconds at the thighs.'), (
    'Закачи лост или въже на горния скрипец. Застани с лице към него, отстъпи малко назад и се наклони леко напред от таза.',
    'Дръж дръжката на височина на очите с почти прави ръце.|Свали дръжката по дъга към бедрата.|Задръж за миг.|Остави дръжката бавно да се върне до височината на очите.',
    'Сгъване на лактите, така че движението става разгъване за трицепс.|Люлеене на тялото, за да преместиш тежестта.',
    'По-малка тежест.',
    'Задръж две секунди при бедрата.'))

guide('Dumbbell reverse fly', (
    'Hold a light dumbbell in each hand. Bend your knees a little and lean forward from the hips until your chest is nearly level with the floor.',
    'Let your arms hang down with a slight bend in the elbows.|Lift your arms out to the sides until they are level with your body.|Pause briefly.|Lower slowly.',
    'Using weights so heavy that you have to swing.|Lifting the head and arching the neck.',
    'Rest your chest on an incline bench, or use lighter weights.',
    'Reverse pec deck, or a longer pause at the top.'), (
    'Дръж по един лек дъмбел във всяка ръка. Сгъни леко коленете и се наклони напред от таза, докато гърдите станат почти успоредни на пода.',
    'Остави ръцете да висят с леко сгънати лакти.|Вдигни ръцете встрани, докато се изравнят с тялото.|Задръж за миг.|Спусни бавно.',
    'Толкова тежки дъмбели, че трябва да се люлееш.|Вдигане на главата и извиване на врата.',
    'С гърди на наклонена пейка или с по-леки дъмбели.',
    'Обратен флайс на машина или по-дълга пауза горе.'))

guide('Reverse pec deck', (
    'Sit facing the machine with your chest against the pad. Set the handles so your arms are straight in front of you at shoulder height.',
    'Grip the handles with a slight bend in your elbows.|Open your arms out to the sides until they line up with your body.|Pause briefly.|Bring the handles back slowly.',
    'Lifting the chest off the pad.|Shrugging the shoulders.',
    'Lighter weight.',
    'Pause for two seconds with the arms open.'), (
    'Седни с лице към машината и гърди на облегалката. Нагласи дръжките така, че ръцете да са прави пред теб на височина на раменете.',
    'Хвани дръжките с леко сгънати лакти.|Разтвори ръцете встрани, докато се изравнят с тялото.|Задръж за миг.|Върни дръжките бавно.',
    'Гърдите се отлепят от облегалката.|Повдигане на раменете.',
    'По-малка тежест.',
    'Задръж две секунди с разтворени ръце.'))

guide('Cable lateral raise', (
    'Set a pulley at the lowest point and stand side-on to it. Hold the handle with the hand farther from the machine.',
    'Hold the machine with your free hand for balance.|Raise your arm out to the side until your hand reaches shoulder height.|Pause briefly.|Lower slowly. Do all reps, then switch sides.',
    'Leaning away from the machine to lift more.|Shrugging the shoulder.',
    'Lighter weight, or dumbbell lateral raise.',
    'Longer pause at the top.'), (
    'Нагласи скрипеца на най-ниската позиция и застани странично до него. Хвани дръжката с ръката, която е по-далеч от машината.',
    'Хвани се за машината със свободната ръка за равновесие.|Вдигни ръката встрани, докато дланта стигне височината на раменете.|Задръж за миг.|Спусни бавно. Направи всички повторения и смени страната.',
    'Накланяне встрани от машината, за да вдигнеш повече.|Повдигане на рамото.',
    'По-малка тежест или странично повдигане с дъмбели.',
    'По-дълга пауза горе.'))

guide('Machine shoulder press', (
    'Sit with your back against the pad. Set the seat so the handles start at about shoulder height.',
    'Grip the handles and tighten your belly.|Press the handles up until your arms are almost straight.|Lower them slowly back to shoulder height.',
    'Arching the lower back away from the pad.|Letting the weights slam down.',
    'Lighter weight.',
    'Dumbbell shoulder press.'), (
    'Седни с гръб към облегалката. Нагласи седалката така, че дръжките да започват около височината на раменете.',
    'Хвани дръжките и стегни корема.|Избутай дръжките нагоре, докато ръцете станат почти прави.|Спусни ги бавно до височината на раменете.',
    'Кръстът се отлепя от облегалката.|Тежестите се удрят при спускането.',
    'По-малка тежест.',
    'Раменна преса с дъмбели.'))

guide('Dumbbell shrug', (
    'Stand tall with a dumbbell in each hand by your sides, palms facing in.',
    'Keep your arms straight and relaxed.|Lift your shoulders straight up towards your ears.|Hold for one second.|Lower slowly.',
    'Rolling the shoulders in circles.|Bending the elbows to help.',
    'Lighter dumbbells.',
    'Hold the top for three seconds.'), (
    'Застани изправен с по един дъмбел покрай тялото, длани навътре.',
    'Дръж ръцете прави и отпуснати.|Вдигни раменете право нагоре към ушите.|Задръж една секунда.|Спусни бавно.',
    'Въртене на раменете в кръг.|Сгъване на лактите за помощ.',
    'По-леки дъмбели.',
    'Задръж три секунди горе.'))

guide('Hammer curl', (
    'Stand tall with a dumbbell in each hand by your sides, palms facing each other.',
    'Keep your elbows close to your sides.|Bend your elbows and lift the dumbbells towards your shoulders, palms still facing in.|Lower slowly to straight arms.',
    'Swinging the body.|Elbows moving forward.',
    'Lighter dumbbells or one arm at a time.',
    'Slow the lowering to three seconds.'), (
    'Застани изправен с по един дъмбел покрай тялото, длани една към друга.',
    'Дръж лактите близо до тялото.|Сгъни лактите и вдигни дъмбелите към раменете, като дланите остават навътре.|Спусни бавно до прави ръце.',
    'Люлеене на тялото.|Лактите излизат напред.',
    'По-леки дъмбели или с една ръка.',
    'Спускане за три секунди.'))

guide('EZ-bar curl', (
    'Stand tall holding the bent EZ bar on its angled grips, arms straight in front of your thighs.',
    'Keep your elbows by your sides.|Bend your elbows and lift the bar towards your shoulders.|Lower slowly to straight arms.',
    'Leaning back to lift the bar.|Letting the bar drop quickly.',
    'Lighter bar, or dumbbell curl.',
    'Slow the lowering to three seconds.'), (
    'Застани изправен и хвани кривия лост за наклонените части, с прави ръце пред бедрата.',
    'Дръж лактите покрай тялото.|Сгъни лактите и вдигни лоста към раменете.|Спусни бавно до прави ръце.',
    'Накланяне назад, за да вдигнеш лоста.|Бързо пускане на лоста.',
    'По-лек лост или сгъване с дъмбели.',
    'Спускане за три секунди.'))

guide('Cable curl', (
    'Attach a bar or rope to a low pulley. Stand facing it and hold the handle with arms straight.',
    'Keep your elbows close to your sides.|Bend your elbows and bring the handle towards your shoulders.|Lower slowly to straight arms.',
    'Leaning back to pull with body weight.|Letting the weight stack drop.',
    'Lighter weight.',
    'One arm at a time, or a pause at the top.'), (
    'Закачи лост или въже на долния скрипец. Застани с лице към него и хвани дръжката с прави ръце.',
    'Дръж лактите близо до тялото.|Сгъни лактите и придърпай дръжката към раменете.|Спусни бавно до прави ръце.',
    'Накланяне назад, за да дърпаш с тежестта на тялото.|Тежестите падат при връщането.',
    'По-малка тежест.',
    'С една ръка или с пауза горе.'))

guide('Overhead cable triceps extension', (
    'Attach a rope to a pulley. Hold the rope behind your head, turn away from the machine and step forward into a split stance.',
    'Point your elbows forward, near your head.|Straighten your arms to push the rope forward and up.|Bend your elbows slowly to bring the rope back behind your head.',
    'Elbows spreading wide.|Arching the lower back.',
    'Lighter weight, or triceps pushdown.',
    'Slower return and a pause with the arms straight.'), (
    'Закачи въже на скрипеца. Хвани въжето зад главата, обърни се с гръб към машината и направи крачка напред в разкрач.',
    'Насочи лактите напред, близо до главата.|Изпъни ръцете, за да избуташ въжето напред и нагоре.|Сгъни лактите бавно и върни въжето зад главата.',
    'Лактите се разтварят встрани.|Извиване на кръста.',
    'По-малка тежест или разгъване за трицепс на скрипец.',
    'По-бавно връщане и пауза с прави ръце.'))

guide('EZ-bar lying triceps extension', (
    'Lie on a flat bench holding an EZ bar over your chest with straight arms. Start with a light weight.',
    'Keep your upper arms still and pointing up.|Bend your elbows to lower the bar slowly towards your forehead.|Straighten your arms to lift the bar back up.',
    'Moving the upper arms so it turns into a press.|Lowering the bar quickly towards the head.',
    'Use dumbbells, or do a triceps pushdown.',
    'Lower the bar behind your head for a longer movement.'), (
    'Легни на хоризонтална пейка с крив лост над гърдите и прави ръце. Започни с малка тежест.',
    'Дръж горната част на ръцете неподвижна и насочена нагоре.|Сгъни лактите и спусни лоста бавно към челото.|Изпъни ръцете, за да вдигнеш лоста обратно.',
    'Горната част на ръцете се движи и упражнението става преса.|Бързо спускане на лоста към главата.',
    'С дъмбели или разгъване за трицепс на скрипец.',
    'Спусни лоста зад главата за по-дълго движение.'))

guide('Side plank', (
    'Lie on your side with your elbow under your shoulder and your legs straight, one foot on top of the other.',
    'Tighten your belly.|Lift your hips so your body is straight from head to feet.|Hold and breathe calmly.|Lower slowly and switch sides.',
    'Hips dropping towards the floor.|Rolling the chest forward or back.',
    'Bend your knees and support yourself on them.',
    'Lift the top leg, or hold for longer.'), (
    'Легни на една страна с лакът под рамото и прави крака, едното стъпало върху другото.',
    'Стегни корема.|Вдигни таза, така че тялото да е право от главата до стъпалата.|Задръж и дишай спокойно.|Спусни се бавно и смени страната.',
    'Тазът пада към пода.|Гърдите се завъртат напред или назад.',
    'Сгъни коленете и се опри на тях.',
    'Вдигни горния крак или задръж по-дълго.'))

guide('Dead bug', (
    'Lie on your back with arms pointing to the ceiling and knees bent at a right angle above your hips.',
    'Press your lower back gently into the floor.|Slowly lower one arm behind your head and the opposite leg towards the floor.|Stop before your lower back lifts.|Return and repeat on the other side.',
    'Lower back arching off the floor.|Moving fast and holding your breath.',
    'Move only the legs, or only the arms.',
    'Hold a light weight in your hands, or move slower.'), (
    'Легни по гръб с ръце, насочени към тавана, и колене, сгънати под прав ъгъл над таза.',
    'Притисни леко кръста към пода.|Спусни бавно едната ръка зад главата и противоположния крак към пода.|Спри, преди кръстът да се отлепи.|Върни се и повтори от другата страна.',
    'Кръстът се извива и отлепя от пода.|Бързо движение и задържане на дъха.',
    'Движи само краката или само ръцете.',
    'Лека тежест в ръцете или по-бавно движение.'))

guide('Pallof press', (
    'Set a pulley at chest height and stand side-on to it. Hold the handle with both hands at your chest and step away until the cable is tight.',
    'Stand with feet hip-width apart and tighten your belly.|Press the handle straight out in front of your chest.|Hold for two seconds without letting your body turn.|Bring the handle back to your chest. Do all reps, then switch sides.',
    'Letting the body twist towards the machine.|Standing so close that there is no tension.',
    'Lighter weight, or kneel on both knees.',
    'Heavier weight, or stand with feet together.'), (
    'Нагласи скрипеца на височина на гърдите и застани странично до него. Хвани дръжката с двете ръце пред гърдите и се отдалечи, докато въжето се опъне.',
    'Застани със стъпала на ширина на таза и стегни корема.|Избутай дръжката право напред от гърдите.|Задръж две секунди, без да позволяваш на тялото да се завърти.|Върни дръжката към гърдите. Направи всички повторения и смени страната.',
    'Тялото се завърта към машината.|Стоиш толкова близо, че няма съпротивление.',
    'По-малка тежест или на колене.',
    'По-голяма тежест или със събрани стъпала.'))

guide('Cable crunch', (
    'Attach a rope to a high pulley. Kneel facing the machine and hold the rope ends beside your head.',
    'Keep your hips still above your knees.|Curl your ribs down towards your hips, rounding your upper back.|Pause briefly at the bottom.|Rise slowly back up.',
    'Sitting back on the heels and pulling with the hips.|Pulling the rope with the arms.',
    'Lighter weight, or crunches on the floor.',
    'Pause for two seconds at the bottom.'), (
    'Закачи въже на горния скрипец. Застани на колене с лице към машината и дръж краищата на въжето до главата.',
    'Дръж таза неподвижен над коленете.|Сгъни ребрата надолу към таза, като закръгляш горната част на гърба.|Задръж за миг долу.|Изправи се бавно.',
    'Сядане назад на петите и дърпане с таза.|Дърпане на въжето с ръцете.',
    'По-малка тежест или коремни преси на пода.',
    'Задръж две секунди долу.'))

guide('Back extension', (
    'Set the pad of the back-extension bench just below your hip bones. Hook your heels under the foot rollers.',
    'Cross your arms on your chest.|Bend forward at the hips and lower your chest towards the floor.|Squeeze your buttocks to rise until your body lines up with your legs.|Lower slowly again.',
    'Swinging up past a straight line and arching the back.|Moving fast and jerking.',
    'Make the movement shorter, or set the bench less steep.',
    'Hold a weight plate against your chest.'), (
    'Нагласи възглавницата на римското столче точно под костите на таза. Закачи петите под валяците за краката.',
    'Кръстосай ръце на гърдите.|Наведи се напред от таза и спусни гърдите към пода.|Стегни седалището и се изправи, докато тялото се изравни с краката.|Спусни се бавно отново.',
    'Замятане нагоре над правата линия и извиване на гърба.|Бързо и рязко движение.',
    'По-къс път или по-малък наклон на уреда.',
    'Дръж диск пред гърдите.'))

guide('Neck isometric against hands', (
    'Sit or stand tall. Place your palms on your forehead.',
    'Push your head gently into your hands while your hands push back, so nothing moves.|Hold for about ten seconds, breathing normally.|Relax, then repeat with hands on the back of your head and on each side.',
    'Pushing hard enough to shake.|Holding your breath.',
    'Push more gently and hold for a shorter time.',
    'Hold for longer, still without moving the head.'), (
    'Седни или застани изправен. Постави дланите на челото си.',
    'Натисни леко с главата в дланите, а с дланите обратно, така че нищо да не се движи.|Задръж около десет секунди, като дишаш нормално.|Отпусни се и повтори с длани на тила и от двете страни на главата.',
    'Толкова силен натиск, че тялото трепери.|Задържане на дъха.',
    'По-лек натиск и по-кратко задържане.',
    'По-дълго задържане, пак без движение на главата.'))

guide('Treadmill walk', (
    'Stand on the side rails, clip the safety key to your clothes and start the belt at a slow speed.',
    'Step onto the moving belt and hold the rails only until you feel steady.|Walk near the middle of the belt with your arms swinging naturally.|Raise the speed or slope a little at a time.|Slow down for the last few minutes before stopping.',
    'Holding the rails tightly the whole time.|Walking right at the front, close to the console.',
    'Lower speed and no slope.',
    'Raise the slope while keeping a steady walk.'), (
    'Застани на страничните ръбове, закачи предпазния ключ за дрехите си и пусни лентата на ниска скорост.',
    'Стъпи на движещата се лента и се дръж за перилата само докато се почувстваш стабилно.|Ходи близо до средата на лентата, с естествено движение на ръцете.|Увеличавай скоростта или наклона постепенно.|Намали темпото в последните няколко минути преди да спреш.',
    'Здраво държане за перилата през цялото време.|Ходене най-отпред, до таблото.',
    'По-ниска скорост и без наклон.',
    'По-голям наклон при равномерно ходене.'))

guide('Stationary bike', (
    'Set the seat height so your knee stays slightly bent when the pedal is at its lowest point. Fasten the pedal straps if there are any.',
    'Start pedalling at a light resistance.|Sit tall and keep your knees in line with your feet.|Raise the resistance a little at a time.|Ease off for the last few minutes.',
    'Seat so low that the knees come up high.|Rocking the hips side to side.',
    'Lower resistance and a shorter ride.',
    'Intervals: one minute harder, one minute easy.'), (
    'Нагласи височината на седалката така, че коляното да остава леко сгънато, когато педалът е най-ниско. Закопчай каишките на педалите, ако има.',
    'Започни да въртиш с леко съпротивление.|Седни изправен и дръж коленете на една линия със стъпалата.|Увеличавай съпротивлението постепенно.|Намали натоварването в последните няколко минути.',
    'Толкова ниска седалка, че коленете се вдигат високо.|Люлеене на таза встрани.',
    'По-малко съпротивление и по-кратко каране.',
    'Интервали: минута по-силно, минута леко.'))

guide('Elliptical trainer', (
    'Step onto the pedals one foot at a time, holding the handles. Start at a light resistance.',
    'Keep your whole foot on the pedal.|Push and pull the handles while your legs move in a smooth loop.|Stand tall without leaning on the handles.|Raise the resistance a little at a time, then ease off at the end.',
    'Leaning heavily on the handles.|Rising onto the toes.',
    'Lower resistance and a shorter session.',
    'Intervals, or pedal backwards for variety.'), (
    'Стъпи на педалите с по един крак, като се държиш за дръжките. Започни с леко съпротивление.',
    'Дръж цялото стъпало на педала.|Бутай и дърпай дръжките, докато краката се движат в плавен кръг.|Стой изправен, без да се облягаш на дръжките.|Увеличавай съпротивлението постепенно и намали в края.',
    'Силно облягане на дръжките.|Повдигане на пръсти.',
    'По-малко съпротивление и по-кратко занимание.',
    'Интервали или въртене назад за разнообразие.'))
