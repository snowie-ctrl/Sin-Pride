// Gluttony's app/tests/tst_pages.cpp at c1ed705 is the model: the real Main.qml, NavShell and pages over the real
// services, the server faked, clicks sent to the offscreen window only. Each page task adds its cases here.
#include <functional>
#include <QBuffer>
#include <QDir>
#include <QFile>
#include <QFont>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlApplicationEngine>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSettings>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QUrlQuery>
#include <QtQml/QQmlExtensionPlugin>

#include <memory>

#include "FakeServer.h"
#include "api/Api.h"
#include "assets/Preferences.h"
#include "services/AccountStore.h"
#include "services/Catalog.h"
#include "services/ExerciseStore.h"
#include "services/Nav.h"
#include "services/Profile.h"
#include "services/Programs.h"
#include "services/Progress.h"
#include "services/Session.h"
#include "services/Workouts.h"
#include "services/Wiring.h"

Q_IMPORT_QML_PLUGIN(PridePlugin)

static QString path(const char *route)
{
    return QStringLiteral("/api/pride") + QLatin1String(route);
}

static const QByteArray signedIn = R"({"status":"ok","UID":7,"username":"stub","token":"tok"})";
static const QString pictureOne = QStringLiteral("0123456789abcdef0123.jpg");
static const QString pictureTwo = QStringLiteral("1123456789abcdef0123.jpg");

// Three shown exercises and one hidden, by name. Barbell Curl has two pictures; Kettlebell Halo has none and no
// steps; Old Row has left the catalog.
static QByteArray catalogJson()
{
    return R"({"status":"ok","data":{"version":"v1","exercises":[
 {"id":1,"key":"Barbell_Curl","source":"free-exercise-db","licence":"Unlicense","name":"Barbell Curl",
  "category":"strength","level":"beginner","measure":"weight_reps","region":"upper","removed":false,
  "primary":["biceps"],"secondary":["forearms"],"equipment":["barbell"],
  "steps":["Stand up with the bar.","Curl it up.","Lower it slowly."],
  "pictures":["0123456789abcdef0123.jpg","1123456789abcdef0123.jpg"]},
 {"id":5,"key":"Kettlebell_Halo","source":"free-exercise-db","licence":"Unlicense","name":"Kettlebell Halo",
  "category":"strength","level":"beginner","measure":"weight_reps","region":"upper","removed":false,
  "primary":["shoulders"],"secondary":[],"equipment":["kettlebell"],"steps":[],"pictures":[]},
 {"id":9,"key":"Old_Row","source":"free-exercise-db","licence":"Unlicense","name":"Old Row",
  "category":"strength","level":"beginner","measure":"weight_reps","region":"upper","removed":true,
  "primary":["middle back"],"secondary":[],"equipment":["barbell"],"steps":["Row."],"pictures":[]},
 {"id":7,"key":"Pullups","source":"free-exercise-db","licence":"Unlicense","name":"Pullups",
  "category":"strength","level":"beginner","measure":"reps","region":"upper","removed":false,
  "primary":["lats"],"secondary":["biceps"],"equipment":["bodyweight","pull-up bar"],
  "steps":["Hang.","Pull."],"pictures":[]}]}})";
}

static QByteArray profileJson(const char *intro, const char *equipment = R"(["barbell","bodyweight"])")
{
    return QByteArray(R"({"status":"ok","data":{"units":"lb","goal":"general","daysPerWeek":3,"upperIncrement":5.0,)"
                      R"("lowerIncrement":10.0,"weekStart":"mon","introState":")") + intro + R"(","equipment":)"
           + equipment + "}}";
}

static QByteArray startersJson(bool withItems = true)
{
    const QByteArray items = withItems
        ? R"([{"exerciseId":1,"name":"Barbell Curl","measure":"weight_reps","sets":3,"repsMin":8,"repsMax":12,"targetSeconds":null,"restSeconds":90}])"
        : "[]";
    return R"({"status":"ok","data":[
 {"key":"foundations","title":"Foundations","blurb":"Two full-body days.","suggested":false,"variant":"dumbbell",
  "days":[0,2,4],"routines":[{"title":"Full body A","items":)" + items + R"(}],"missing":[]},
 {"key":"upperLower","title":"Upper/Lower","blurb":"Upper one day, legs the next.","suggested":true,"variant":"dumbbell",
  "days":[0,1,3,4],"routines":[{"title":"Upper","items":)" + items + R"(},{"title":"Lower","items":)" + items + R"(}],
  "missing":["Plank"]}]})";
}

static QByteArray programJson(int id = 5)
{
    return QByteArray(R"({"status":"ok","data":{"id":)") + QByteArray::number(id) + R"(,"title":"Upper/Lower","active":true,
 "starterKey":"upperLower","schedule":"rotation","days":[{"weekday":0,"routineId":null},{"weekday":1,"routineId":null},{"weekday":3,"routineId":null},{"weekday":4,"routineId":null}],"updatedAt":"2026-11-15T09:00:00Z","routines":[
 {"id":50,"title":"Upper","items":[{"id":500,"exerciseId":1,"sets":3,"repsMin":8,"repsMax":12,"targetWeight":135,
  "targetUnit":"lb","targetSeconds":null,"targetDistance":null,"distanceUnit":null,"restSeconds":90,"note":null}]},
 {"id":51,"title":"Lower","items":[]}]}})";
}

static QByteArray pictureBytes()
{
    QImage image(32, 24, QImage::Format_RGB32);
    image.fill(Qt::darkMagenta);
    QByteArray bytes;
    QBuffer buffer(&bytes);
    buffer.open(QIODevice::WriteOnly);
    image.save(&buffer, "PNG");
    return bytes;
}


class TestPages : public QObject
{
    Q_OBJECT

    QTemporaryDir dir;
    int runs = 0;
    QString dataDir;
    std::unique_ptr<FakeServer> server;
    std::unique_ptr<Preferences> preferences;
    std::unique_ptr<Api> api;
    std::unique_ptr<Nav> nav;
    std::unique_ptr<AccountStore> accounts;
    std::unique_ptr<Session> session;
    std::unique_ptr<ExerciseStore> exercises;
    std::unique_ptr<Catalog> catalog;
    std::unique_ptr<Profile> profile;
    std::unique_ptr<Programs> programs;
    std::unique_ptr<Workouts> workouts;
    std::unique_ptr<Progress> progress;
    // Declared last, so it is destroyed first: pages go before the services they call.
    std::unique_ptr<QQmlApplicationEngine> engine;

    QQuickWindow *window() const
    {
        return engine ? qobject_cast<QQuickWindow *>(engine->rootObjects().value(0)) : nullptr;
    }

    static QQuickItem *findIn(QQuickItem *root, const QString &name, bool visibleOnly = false)
    {
        QList<QQuickItem *> pending{root};
        while (!pending.isEmpty()) {
            QQuickItem *item = pending.takeFirst();
            if (item->objectName() == name && (!visibleOnly || item->isVisible()))
                return item;
            pending += item->childItems();
        }
        return nullptr;
    }

    QQuickItem *find(const QString &name) const
    {
        return window() ? findIn(window()->contentItem(), name) : nullptr;
    }

    QQuickItem *findVisible(const QString &name) const
    {
        return window() ? findIn(window()->contentItem(), name, true) : nullptr;
    }

    int countVisible(const QString &name) const
    {
        if (!window())
            return 0;
        int found = 0;
        QList<QQuickItem *> pending{window()->contentItem()};
        while (!pending.isEmpty()) {
            QQuickItem *item = pending.takeFirst();
            found += item->objectName() == name && item->isVisible();
            pending += item->childItems();
        }
        return found;
    }

    // Every visible item with this objectName, in the order the tree holds them (a Grid's cells in their order).
    QList<QQuickItem *> visibleItems(const QString &name) const
    {
        QList<QQuickItem *> found;
        if (!window())
            return found;
        QList<QQuickItem *> pending{window()->contentItem()};
        while (!pending.isEmpty()) {
            QQuickItem *item = pending.takeFirst();
            if (item->objectName() == name && item->isVisible())
                found << item;
            pending += item->childItems();
        }
        return found;
    }

    // An item of a MoreMenu, reached through the Menu itself (its delegates are not in the item tree), or null.
    QQuickItem *moreItem(const char *menuName, const char *itemName) const
    {
        QQuickItem *more = find(menuName);
        QObject *menu = more ? more->property("popupMenu").value<QObject *>() : nullptr;
        if (!menu)
            return nullptr;
        for (int i = 0; i < menu->property("count").toInt(); ++i) {
            QQuickItem *candidate = nullptr;
            QMetaObject::invokeMethod(menu, "itemAt", Q_RETURN_ARG(QQuickItem *, candidate), Q_ARG(int, i));
            if (candidate && candidate->objectName() == QLatin1String(itemName))
                return candidate;
        }
        return nullptr;
    }

    // Picks an item of an open MoreMenu, as a click on it would.
    static void pick(QQuickItem *item)
    {
        QMetaObject::invokeMethod(item, "triggered");
    }

    bool moreMenuIsOpen(const char *menuName) const
    {
        QQuickItem *more = find(menuName);
        QObject *menu = more ? more->property("popupMenu").value<QObject *>() : nullptr;
        return menu && menu->property("visible").toBool();
    }

    // A long page (Settings) holds controls below the window's edge; a click there would miss. Scrolls every Flickable
    // above the item just far enough to show it.
    static void scrollIntoView(QQuickItem *item)
    {
        for (QQuickItem *flick = item->parentItem(); flick; flick = flick->parentItem()) {
            const auto content = qvariant_cast<QQuickItem *>(flick->property("contentItem"));
            if (!content || !flick->property("contentY").isValid() || !flick->property("contentHeight").isValid())
                continue;
            const qreal top = item->mapToItem(content, QPointF(0, 0)).y();
            const qreal viewTop = flick->property("contentY").toReal();
            if (top >= viewTop && top + item->height() <= viewTop + flick->height())
                continue;
            const qreal farthest = qMax<qreal>(0, flick->property("contentHeight").toReal() - flick->height());
            flick->setProperty("contentY", qBound<qreal>(0, top - 20, farthest));
        }
    }

    // A page lays itself out in the frame after it appears; tests that map an item to the window wait for that first.
    void settle()
    {
        QSignalSpy framed(window(), &QQuickWindow::frameSwapped);
        window()->update();
        framed.wait(250);
    }

    void click(QQuickItem *item)
    {
        QVERIFY(item);
        // A page lays itself out in the frame after it appears; without this wait a click now and then landed beside
        // its target on a busy machine (Gluttony's lesson). The item is scrolled into view only after that layout,
        // and given a frame more to settle there.
        QSignalSpy framed(window(), &QQuickWindow::frameSwapped);
        window()->update();
        framed.wait(250);
        scrollIntoView(item);
        window()->update();
        framed.wait(250);
        const QPointF centre = item->mapToScene(QPointF(item->width() / 2, item->height() / 2));
        QTest::mouseClick(window(), Qt::LeftButton, Qt::NoModifier, centre.toPoint());
    }

    // QTest has no keyClicks for a window, so the letters go one by one.
    void type(const QString &text)
    {
        for (const QChar ch : text) {
            if (ch == QLatin1Char(' '))
                QTest::keyClick(window(), Qt::Key_Space);
            else
                QTest::keyClick(window(), ch.toLatin1());
        }
    }

    QList<QUrl> requestsTo(const char *route) const
    {
        QList<QUrl> found;
        for (const QUrl &url : server->requests)
            if (url.path() == path(route))
                found << url;
        return found;
    }

    QJsonObject lastBodyTo(const char *route) const
    {
        for (int i = server->requests.size() - 1; i >= 0; --i)
            if (server->requests[i].path() == path(route) && !server->bodies[i].isEmpty())
                return QJsonDocument::fromJson(server->bodies[i]).object();
        return {};
    }

    // By method too, for routes that answer a GET and a PUT.
    QList<QUrl> requestsTo(const char *method, const QString &route) const
    {
        QList<QUrl> found;
        for (int i = 0; i < server->requests.size(); ++i)
            if (server->methods[i] == method && server->requests[i].path() == path(route.toUtf8().constData()))
                found << server->requests[i];
        return found;
    }

    QJsonObject lastBodyTo(const char *method, const QString &route) const
    {
        for (int i = server->requests.size() - 1; i >= 0; --i)
            if (server->methods[i] == method && server->requests[i].path() == path(route.toUtf8().constData())
                && !server->bodies[i].isEmpty())
                return QJsonDocument::fromJson(server->bodies[i]).object();
        return {};
    }

    // The app as main.cpp builds it; the device signs itself in at once unless a test answers otherwise.
    void start()
    {
        engine = std::make_unique<QQmlApplicationEngine>();
        QQmlContext *context = engine->rootContext();
        context->setContextProperty("Preferences", preferences.get());
        context->setContextProperty("Nav", nav.get());
        context->setContextProperty("Session", session.get());
        context->setContextProperty("ExerciseStore", exercises.get());
        context->setContextProperty("Catalog", catalog.get());
        context->setContextProperty("Profile", profile.get());
        context->setContextProperty("Programs", programs.get());
        context->setContextProperty("Workouts", workouts.get());
        context->setContextProperty("Progress", progress.get());
        engine->loadFromModule("Pride", "Main");
        QVERIFY(window());
        window()->resize(1600, 1000);
        session->identifyDevice();
    }

    // Signed in and on Today, for the Today page's tests.
    void startOnToday()
    {
        start();
        QTRY_VERIFY(findVisible("todayPage"));
    }

    // Signed in and on the Catalog, the catalog arrived. Signing in lands on Today, so these tests ask for the
    // Catalog as the start page.
    void startSignedIn()
    {
        nav->setStartPage("catalog-page");
        start();
        QTRY_VERIFY(findVisible("catalogPage"));
        // Own exercises, when a test has some, add to the three the catalog holds.
        QTRY_VERIFY(catalog->shownCount() >= 3);
    }

    // A new account, intro pending; PUT /profile answers done, as the server would once the intro is finished.
    void startInTheIntro()
    {
        server->responses[path("/profile")] = profileJson("pending", "[]");
        server->methodResponses["PUT " + path("/profile")] = profileJson("done", R"(["dumbbell","bodyweight","bench"])");
        server->responses[path("/starters")] = startersJson();
        start();
        QTRY_VERIFY(findVisible("introPage"));
    }

    void walkToTheStarter()
    {
        click(find("introNext"));
        QTRY_VERIFY(findVisible("introDays-4"));
        click(find("introDays-4"));
        click(find("introNext"));
        QTRY_VERIFY(findVisible("introPreset-dumbbells"));
        click(find("introPreset-dumbbells"));
        click(find("introNext"));
        QTRY_VERIFY(findVisible("introGoal-muscle"));
        click(find("introGoal-muscle"));
        click(find("introNext"));
        QTRY_VERIFY(findVisible("introStarterTitle"));
    }

    // An item's rectangle in the window, for "inside its card" checks.
    static QRectF sceneRect(QQuickItem *item)
    {
        return QRectF(item->mapToScene(QPointF(0, 0)), item->size());
    }

    // The add panel's tile for an exercise, by its name.
    QQuickItem *pickerTile(const QString &name) const
    {
        for (QQuickItem *tile : visibleItems(QStringLiteral("pickerRow")))
            if (tile->property("exerciseName").toString() == name)
                return tile;
        return nullptr;
    }

    // The card lowest in the routine's list.
    QQuickItem *lastItemRow() const
    {
        QQuickItem *last = nullptr;
        for (QQuickItem *row : visibleItems(QStringLiteral("itemRow")))
            if (!last || row->y() > last->y())
                last = row;
        return last;
    }

    // Upper/Lower with routine 50 holding `count` items, ids 500 on, each Barbell Curl (1) except the last, which is
    // `lastExerciseId`. Plain strings: moc stumbles on a raw string that opens a brace it does not close.
    static QByteArray programWithItems(int count, int lastExerciseId = 1)
    {
        QByteArray items;
        for (int i = 0; i < count; ++i) {
            if (i > 0)
                items += ",";
            items += "{\"id\":" + QByteArray::number(500 + i) + ",\"exerciseId\":"
                     + QByteArray::number(i == count - 1 ? lastExerciseId : 1)
                     + ",\"sets\":3,\"repsMin\":8,\"repsMax\":12,\"targetWeight\":null,\"targetUnit\":null,"
                       "\"targetSeconds\":null,\"targetDistance\":null,\"distanceUnit\":null,\"restSeconds\":90,"
                       "\"note\":null}";
        }
        return "{\"status\":\"ok\",\"data\":{\"id\":5,\"title\":\"Upper/Lower\",\"active\":true,"
               "\"starterKey\":\"upperLower\",\"days\":[0,1,3,4],\"updatedAt\":\"2026-11-15T09:00:00Z\","
               "\"routines\":[{\"id\":50,\"title\":\"Upper\",\"items\":[" + items
               + "]},{\"id\":51,\"title\":\"Lower\",\"items\":[]}]}}";
    }

private slots:
    void initTestCase()
    {
        const QString secrets = dir.filePath("secrets.json");
        QFile file(secrets);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write("{\"apiBase\": \"http://127.0.0.1:1/api/pride\"}");
        file.close();
        qputenv("PRIDE_SECRETS", secrets.toUtf8());
        // Before any Preferences exists, so the owner's real ini is never read or written.
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, dir.filePath("settings"));
    }

    void init()
    {
        server = std::make_unique<FakeServer>();
        server->responses[path("/device/identify")] = signedIn;
        server->responses[path("/catalog")] = catalogJson();
        server->responses[path("/profile")] = profileJson("done");
        server->responses[path("/programs")] = R"({"status":"ok","data":[]})";
        server->responses[path("/today")] = R"({"status":"ok","data":{"program":null,"nextUp":null,"plannedDay":null,"week":[
 {"date":"2026-11-16","weekday":0,"planned":false,"done":false},{"date":"2026-11-17","weekday":1,"planned":false,"done":false},
 {"date":"2026-11-18","weekday":2,"planned":false,"done":false},{"date":"2026-11-19","weekday":3,"planned":false,"done":false},
 {"date":"2026-11-20","weekday":4,"planned":false,"done":false},{"date":"2026-11-21","weekday":5,"planned":false,"done":false},
 {"date":"2026-11-22","weekday":6,"planned":false,"done":false}]}})";
        server->responses[path("/exercises")] = R"({"status":"ok","data":[]})";
        // A fresh data folder each test: no account and no catalog copy carry over.
        dataDir = dir.filePath(QStringLiteral("data-%1").arg(++runs));
        preferences = std::make_unique<Preferences>();
        api = std::make_unique<Api>();
        api->setBases(QString(), QStringLiteral("http://127.0.0.1:%1/api/pride").arg(server->serverPort()));
        nav = std::make_unique<Nav>();
        accounts = std::make_unique<AccountStore>(dataDir);
        session = std::make_unique<Session>(*api);
        exercises = std::make_unique<ExerciseStore>(*api, dataDir);
        catalog = std::make_unique<Catalog>(*exercises, *api);
        profile = std::make_unique<Profile>(*api);
        programs = std::make_unique<Programs>(*api);
        programs->setToday(QDate(2026, 11, 17));
        workouts = std::make_unique<Workouts>(*api);
        progress = std::make_unique<Progress>(*api);
        server->responses[path("/routines")] = R"({"status":"ok","data":[]})";
        server->responses[path("/workouts")] = R"({"status":"ok","data":[]})";
        server->responses[path("/records")] = R"({"status":"ok","data":[]})";
        wireServices(*session, *accounts, *exercises, *catalog, *profile, *programs, *workouts, *progress);
    }

    void cleanup()
    {
        engine.reset();
        progress.reset();
        workouts.reset();
        programs.reset();
        profile.reset();
        catalog.reset();
        exercises.reset();
        session.reset();
        accounts.reset();
        nav.reset();
        api.reset();
        preferences.reset();
        server.reset();
    }

    // ---- Sign-in and the shell ----

    void aKnownDeviceLandsOnTodayAndLoadsWhatIsTheirs()
    {
        start();
        QTRY_VERIFY(findVisible("navShell"));
        QCOMPARE(nav->currentPage(), QStringLiteral("today-page"));
        QTRY_VERIFY(findVisible("todayPage"));
        for (const char *route : {"/catalog", "/profile", "/programs", "/today", "/exercises"})
            QTRY_COMPARE(requestsTo(route).size(), 1);
    }

    static QByteArray todayJson(const char *items, const char *planned = R"("2026-11-19")", const char *crowns = "[]")
    {
        return QByteArray(R"({"status":"ok","data":{"program":{"id":5,"title":"Upper/Lower"},
 "nextUp":{"routineId":51,"title":"Lower","items":)") + items + R"(},"plannedDay":)" + planned + R"(,"crowns":)" + crowns + R"(,"week":[
 {"date":"2026-11-16","weekday":0,"planned":false,"done":true},{"date":"2026-11-17","weekday":1,"planned":false,"done":false},
 {"date":"2026-11-18","weekday":2,"planned":false,"done":false},{"date":"2026-11-19","weekday":3,"planned":true,"done":false},
 {"date":"2026-11-20","weekday":4,"planned":true,"done":false},{"date":"2026-11-21","weekday":5,"planned":false,"done":false},
 {"date":"2026-11-22","weekday":6,"planned":false,"done":false}]}})";
    }

    // Upper/Lower on set days (Upper Mon/Thu, Lower Tue/Fri), Monday done. restDay, the routine of today and the routine
    // next up (a JSON object without its items, or "null") as given; the week names each day's routine.
    static QByteArray todayDaysJson(const char *items, bool restDay, const char *today, const char *nextUp,
                                    const char *planned)
    {
        const QByteArray next = QByteArray(nextUp) == "null" ? QByteArray("null")
                                                             : QByteArray(nextUp) + R"(,"items":)" + items + "}";
        return QByteArray(R"({"status":"ok","data":{"program":{"id":5,"title":"Upper/Lower"},"schedule":"days","restDay":)")
               + (restDay ? "true" : "false") + R"(,"today":)" + today + R"(,"nextUp":)" + next
               + R"(,"plannedDay":)" + planned + R"(,"crowns":[],"week":[
 {"date":"2026-11-16","weekday":0,"planned":false,"done":true,"routine":{"routineId":50,"title":"Upper"}},
 {"date":"2026-11-17","weekday":1,"planned":)" + (restDay ? "false" : "true") + R"(,"done":false,"routine":{"routineId":51,"title":"Lower"}},
 {"date":"2026-11-18","weekday":2,"planned":false,"done":false,"routine":null},
 {"date":"2026-11-19","weekday":3,"planned":true,"done":false,"routine":{"routineId":50,"title":"Upper"}},
 {"date":"2026-11-20","weekday":4,"planned":true,"done":false,"routine":{"routineId":51,"title":"Lower"}},
 {"date":"2026-11-21","weekday":5,"planned":false,"done":false,"routine":null},
 {"date":"2026-11-22","weekday":6,"planned":false,"done":false,"routine":null}]}})";
    }

    // The curl as a ramp with last time's three sets and an open shift of 5 lb (routine planning spec section 1).
    static const char *rampCurlItem()
    {
        return R"([{"id":510,"exerciseId":1,"sets":3,"repsMin":null,"repsMax":null,"targetWeight":null,"targetUnit":"lb",
  "targetSeconds":null,"targetDistance":null,"distanceUnit":null,"restSeconds":90,"note":null,"measure":"weight_reps",
  "ramp":[{"repsMin":10,"repsMax":12,"targetWeight":135},{"repsMin":8,"repsMax":10,"targetWeight":155},
          {"repsMin":6,"repsMax":8,"targetWeight":175}],
  "last":{"workoutId":69,"performedOn":"2026-11-12","sets":[
   {"warmup":false,"weight":135,"weightUnit":"lb","reps":12,"seconds":null,"distance":null,"distanceUnit":null},
   {"warmup":false,"weight":155,"weightUnit":"lb","reps":10,"seconds":null,"distance":null,"distanceUnit":null},
   {"warmup":false,"weight":175,"weightUnit":"lb","reps":8,"seconds":null,"distance":null,"distanceUnit":null}]},
  "suggestion":{"id":9,"itemId":510,"kind":"increase","weight":null,"unit":"lb","repsMin":null,"repsMax":null,
   "seconds":null,"shift":5,"repsShift":null,"basedOn":69,"state":"open"}}])";
    }

    static const char *curlItem()
    {
        return R"([{"id":510,"exerciseId":1,"sets":3,"repsMin":8,"repsMax":12,"targetWeight":135,"targetUnit":"lb",
  "targetSeconds":null,"targetDistance":null,"distanceUnit":null,"restSeconds":90,"note":null}])";
    }

    // n copies of the curl row, each with its own id, for a Today with more than one card.
    static QByteArray curlItems(int n)
    {
        QByteArray list = "[";
        for (int i = 0; i < n; ++i) {
            QByteArray one = QByteArray(curlItem()).mid(1);   // without the opening [
            one.chop(1);                                      // and the closing ]
            one.replace("\"id\":510", "\"id\":" + QByteArray::number(600 + i));
            list += (i ? "," : "") + one;
        }
        return list + "]";
    }

    // The curl row as milestone 3's Today sends it: last time three sets of 135 x 12, and an open step-up to 140.
    static const char *curlItemWithLast(const char *kind = "increase")
    {
        static QByteArray built;
        built = QByteArray(R"([{"id":510,"exerciseId":1,"sets":3,"repsMin":8,"repsMax":12,"targetWeight":135,"targetUnit":"lb",
  "targetSeconds":null,"targetDistance":null,"distanceUnit":null,"restSeconds":90,"note":null,"measure":"weight_reps",
  "last":{"workoutId":69,"performedOn":"2026-11-12","sets":[
   {"warmup":false,"weight":135,"weightUnit":"lb","reps":12,"seconds":null,"distance":null,"distanceUnit":null},
   {"warmup":false,"weight":135,"weightUnit":"lb","reps":12,"seconds":null,"distance":null,"distanceUnit":null},
   {"warmup":false,"weight":135,"weightUnit":"lb","reps":12,"seconds":null,"distance":null,"distanceUnit":null}]},
  "suggestion":{"id":9,"itemId":510,"kind":)") + "\"" + kind + "\"" + R"(,"weight":)" + (QByteArray(kind) == "increase" ? "140" : "null")
                + R"(,"unit":)" + (QByteArray(kind) == "increase" ? "\"lb\"" : "null")
                + R"(,"repsMin":null,"repsMax":null,"seconds":null,"basedOn":69,"state":"open"}}])";
        return built.constData();
    }
    // ---- Today ----

    void todayShowsNextUpWithItsTargets()
    {
        server->responses[path("/today")] = todayJson(curlItem());
        startOnToday();
        QTRY_VERIFY(findVisible("nextUpCard"));
        QCOMPARE(find("nextUpTitle")->property("text").toString(), QStringLiteral("Lower"));
        QCOMPARE(find("nextUpWhen")->property("text").toString(), QStringLiteral("planned for Thursday · 1 exercise · 3 sets"));
        QTRY_COMPARE(countVisible("todayItem"), 1);
        QCOMPARE(find("todayItemName")->property("text").toString(), QStringLiteral("Barbell Curl"));
        QCOMPARE(find("todayItemTarget")->property("text").toString(), QStringLiteral("3 × 8–12 · 135 lb"));
        QVERIFY(!findVisible("todayItemGone"));
    }

    void withNoPlannedDaysItIsWheneverYoureReady()
    {
        server->responses[path("/today")] = todayJson(curlItem(), "null");
        startOnToday();
        QTRY_COMPARE(find("nextUpWhen")->property("text").toString(), QStringLiteral("whenever you're ready · 1 exercise · 3 sets"));
    }

    void theWeekStripShowsDoneAndPlannedAndNeverAMiss()
    {
        server->responses[path("/today")] = todayJson(curlItem());
        startOnToday();
        QTRY_VERIFY(findVisible("dayCell-0"));
        QVERIFY(find("dayCell-0")->property("done").toBool());
        QVERIFY(find("dayCell-1")->property("isToday").toBool());
        QVERIFY(find("dayCell-3")->property("planned").toBool());
        // Wednesday is neither done nor planned: no marker at all, and no word for it.
        QVERIFY(!findIn(find("dayCell-2"), "dayMarker", true));
        // A list, one row per day: the state on the right, Done in the accent, Today on today's row.
        settle();   // the column places its rows on the next polish
        QVERIFY(find("dayCell-1")->y() > find("dayCell-0")->y());
        QQuickItem *done = findIn(find("dayCell-0"), "dayMarker", true);
        QVERIFY(done);
        QCOMPARE(done->property("text").toString(), QStringLiteral("Done"));
        QCOMPARE(done->property("color").value<QColor>(), preferences->property("accentColor").value<QColor>());
        QCOMPARE(findIn(find("dayCell-1"), "dayMarker", true)->property("text").toString(), QStringLiteral("Today"));
    }

    void todaysRowStillSaysTodayOnceItIsDone()
    {
        QByteArray json = todayJson(curlItem());
        json.replace(R"("date":"2026-11-17","weekday":1,"planned":false,"done":false)",
                     R"("date":"2026-11-17","weekday":1,"planned":false,"done":true)");
        server->responses[path("/today")] = json;
        startOnToday();
        QTRY_VERIFY(findVisible("dayCell-1"));
        QQuickItem *mark = findIn(find("dayCell-1"), "dayTodayMark", true);
        QQuickItem *done = findIn(find("dayCell-1"), "dayMarker", true);
        QVERIFY(mark && done);
        QVERIFY(mark->property("text").toString().startsWith(QStringLiteral("Today")));
        QCOMPARE(done->property("text").toString(), QStringLiteral("Done"));
        QCOMPARE(done->property("color").value<QColor>(), preferences->property("accentColor").value<QColor>());
        // A day that is only today has just the one word.
        QVERIFY(!findIn(find("dayCell-0"), "dayTodayMark", true));
    }

    void todayAsksWithTheAppsOwnDate()
    {
        startOnToday();
        QTRY_VERIFY(!requestsTo("/today").isEmpty());
        QCOMPARE(QUrlQuery(requestsTo("/today").last()).queryItemValue("date"), QStringLiteral("2026-11-17"));
    }

    void onARoutinesDayTheThroneShowsItAndTheWeekNamesEachDay()
    {
        // Tuesday 17 November is Lower's day.
        server->responses[path("/today")] = todayDaysJson(curlItem(), false, R"({"routineId":51,"title":"Lower"})",
                                                          R"({"routineId":51,"title":"Lower")", R"("2026-11-17")");
        startOnToday();
        QTRY_VERIFY(findVisible("nextUpCard"));
        QVERIFY(!findVisible("restDayCard"));
        QCOMPARE(find("nextUpTitle")->property("text").toString(), QStringLiteral("Lower"));
        QCOMPARE(find("nextUpWhen")->property("text").toString(), QStringLiteral("planned for today · 1 exercise · 3 sets"));
        QCOMPARE(findIn(find("dayCell-0"), "dayRoutine", true)->property("text").toString(), QStringLiteral("Upper"));
        QCOMPARE(findIn(find("dayCell-1"), "dayRoutine", true)->property("text").toString(), QStringLiteral("Lower"));
        QCOMPARE(findIn(find("dayCell-2"), "dayRoutine", true)->property("text").toString(), QStringLiteral("Rest"));
        // Monday's routine is done: "Upper · Done", Done in the accent.
        QCOMPARE(findIn(find("dayCell-0"), "dayMarker", true)->property("text").toString(), QStringLiteral("Done"));
        // Today's row says Today beside its routine; Thursday is just its routine, with no Planned word.
        QCOMPARE(findIn(find("dayCell-1"), "dayMarker", true)->property("text").toString(), QStringLiteral("Today"));
        QVERIFY(!findIn(find("dayCell-3"), "dayMarker", true));
        QVERIFY(findVisible("logThisWorkout"));
        QVERIFY(find("logThisWorkout")->property("primary").toBool());
    }

    void aPastRoutineDayWithNoWorkoutIsJustItsNameMuted()
    {
        QByteArray json = todayDaysJson(curlItem(), false, R"({"routineId":51,"title":"Lower"})",
                                        R"({"routineId":51,"title":"Lower")", R"("2026-11-17")");
        json.replace(R"("date":"2026-11-16","weekday":0,"planned":false,"done":true)",
                     R"("date":"2026-11-16","weekday":0,"planned":false,"done":false)");
        server->responses[path("/today")] = json;
        startOnToday();
        QTRY_VERIFY(findVisible("dayCell-0"));
        QQuickItem *name = findIn(find("dayCell-0"), "dayRoutine", true);
        QVERIFY(name);
        QCOMPARE(name->property("text").toString(), QStringLiteral("Upper"));
        QCOMPARE(name->property("color").value<QColor>(), preferences->property("textMuted").value<QColor>());
        QVERIFY(!findIn(find("dayCell-0"), "dayMarker", true));
        QVERIFY(!findIn(find("dayCell-0"), "dayTodayMark", true));
    }

    void aRestDayShowsTheRestCardInsteadOfTheThrone()
    {
        // Wednesday 18 November: no routine; Thursday is Upper's.
        programs->setToday(QDate(2026, 11, 18));
        server->responses[path("/today")] = todayDaysJson(curlItem(), true, "null",
                                                          R"({"routineId":50,"title":"Upper")", R"("2026-11-19")");
        startOnToday();
        QTRY_VERIFY(findVisible("restDayCard"));
        QVERIFY(!findVisible("nextUpCard"));
        QCOMPARE(find("restDayEyebrow")->property("text").toString(), QStringLiteral("Rest day"));
        QCOMPARE(find("restDayLine")->property("text").toString(), QStringLiteral("Muscles grow on days like this."));
        QCOMPARE(find("restDayNext")->property("text").toString(), QStringLiteral("Thursday: Upper"));
        QTRY_COMPARE(countVisible("restDayPicture"), 1);
        // Training anyway is one quiet click, and it opens with the next day's routine.
        QQuickItem *log = findVisible("logThisWorkout");
        QVERIFY(log);
        QVERIFY(!log->property("primary").toBool());
        QCOMPARE(log->property("text").toString(), QStringLiteral("Log a workout"));
        click(log);
        QTRY_COMPARE(workouts->routineId(), 50);
        QCOMPARE(nav->currentPage(), QStringLiteral("log-page"));
    }

    void aRestDayWithNothingAssignedHasNoNextLine()
    {
        // Review focus 3: set days with no routine on any day. The rest card stands alone and Log still opens.
        programs->setToday(QDate(2026, 11, 18));
        server->responses[path("/today")] = R"({"status":"ok","data":{"program":{"id":5,"title":"Upper/Lower"},
 "schedule":"days","restDay":true,"today":null,"nextUp":null,"plannedDay":null,"crowns":[],"week":[
 {"date":"2026-11-16","weekday":0,"planned":false,"done":false,"routine":null},
 {"date":"2026-11-17","weekday":1,"planned":false,"done":false,"routine":null},
 {"date":"2026-11-18","weekday":2,"planned":false,"done":false,"routine":null},
 {"date":"2026-11-19","weekday":3,"planned":false,"done":false,"routine":null},
 {"date":"2026-11-20","weekday":4,"planned":false,"done":false,"routine":null},
 {"date":"2026-11-21","weekday":5,"planned":false,"done":false,"routine":null},
 {"date":"2026-11-22","weekday":6,"planned":false,"done":false,"routine":null}]}})";
        startOnToday();
        QTRY_VERIFY(findVisible("restDayCard"));
        QVERIFY(!findVisible("restDayNext"));
        QCOMPARE(countVisible("restDayPicture"), 0);
        QQuickItem *log = findVisible("logThisWorkout");
        QVERIFY(log);
        QVERIFY(!log->property("primary").toBool());
    }

    void setDaysWithRoutinesButNoneAheadShowNoEmptyProgramCard()
    {
        // Set days, a workout already logged today, no routine on any day ahead: the throne has nothing to say, and
        // "has no routines yet" would be untrue (the program has routines, only none planned from here).
        programs->setToday(QDate(2026, 11, 18));
        server->responses[path("/today")] = R"({"status":"ok","data":{"program":{"id":5,"title":"Upper/Lower"},
 "schedule":"days","restDay":false,"today":null,"nextUp":null,"plannedDay":null,"crowns":[],"week":[
 {"date":"2026-11-16","weekday":0,"planned":false,"done":true,"routine":{"routineId":50,"title":"Upper"}},
 {"date":"2026-11-17","weekday":1,"planned":false,"done":false,"routine":null},
 {"date":"2026-11-18","weekday":2,"planned":false,"done":true,"routine":null},
 {"date":"2026-11-19","weekday":3,"planned":false,"done":false,"routine":null},
 {"date":"2026-11-20","weekday":4,"planned":false,"done":false,"routine":null},
 {"date":"2026-11-21","weekday":5,"planned":false,"done":false,"routine":null},
 {"date":"2026-11-22","weekday":6,"planned":false,"done":false,"routine":null}]}})";
        startOnToday();
        QTRY_VERIFY(findVisible("logThisWorkout"));
        QTRY_VERIFY(findVisible("dayCell-0"));
        QVERIFY(!findVisible("noRoutinesCard"));
        QVERIFY(!findVisible("nextUpCard"));
        QVERIFY(!findVisible("restDayCard"));
    }

    void aRampShowsItsTargetAndItsWholeStepUp()
    {
        server->responses[path("/today")] = todayJson(rampCurlItem());
        server->responses[path("/suggestions/9/accept")] = R"({"status":"ok","data":{"suggestion":{"id":9,"state":"accepted"},"programId":5}})";
        startOnToday();
        QTRY_COMPARE(countVisible("todayItem"), 1);
        QCOMPARE(find("todayItemTarget")->property("text").toString(),
                 QStringLiteral("135 → 155 → 175 lb · 10–12 / 8–10 / 6–8"));
        QCOMPARE(find("todayItemSuggestion")->property("text").toString(),
                 QStringLiteral("Every set topped out: try 140 → 160 → 180 lb"));
        click(find("todayTakeIt"));
        QTRY_COMPARE(find("todayNotice")->property("text").toString(),
                     QStringLiteral("Earned it: Barbell Curl goes to 140 → 160 → 180 lb."));
    }

    void aRepsStepUpReadsAsGoingUpRepsOnEverySet()
    {
        QByteArray item = rampCurlItem();
        item.replace(R"("shift":5,"repsShift":null)", R"("shift":null,"repsShift":2)");
        server->responses[path("/today")] = todayJson(item);
        server->responses[path("/suggestions/9/accept")] = R"({"status":"ok","data":{"suggestion":{"id":9,"state":"accepted"},"programId":5}})";
        startOnToday();
        QTRY_VERIFY(findVisible("todayTakeIt"));
        click(find("todayTakeIt"));
        QTRY_COMPARE(find("todayNotice")->property("text").toString(),
                     QStringLiteral("Earned it: Barbell Curl goes up 2 reps on every set."));
    }

    void aStepUpThatNoLongerFitsSaysSo()
    {
        server->responses[path("/today")] = todayJson(rampCurlItem());
        server->statuses[path("/suggestions/9/accept")] = 400;
        server->responses[path("/suggestions/9/accept")] =
            R"({"status":"invalid","field":"shift","message":"the ramp has changed since; this step-up no longer fits it"})";
        startOnToday();
        QTRY_VERIFY(findVisible("todayTakeIt"));
        click(find("todayTakeIt"));
        QTRY_COMPARE(find("todayNotice")->property("text").toString(),
                     QStringLiteral("Your sets changed since; this step-up no longer fits"));
    }

    void logAWorkoutFillsARampSetBySet()
    {
        server->responses[path("/today")] = todayJson(rampCurlItem());
        server->responses[path("/workouts/draft")] =
            QByteArray(R"({"status":"ok","data":{"routineId":51,"title":"Lower","programId":5,"leftOut":0,"items":)")
            + rampCurlItem() + "}}";
        startOnToday();
        QTRY_VERIFY(findVisible("logThisWorkout"));
        click(find("logThisWorkout"));
        QTRY_VERIFY(findVisible("logPage"));
        QTRY_COMPARE(countVisible("setChip"), 3);
        QStringList chips;
        std::function<void(QQuickItem *)> walk = [&](QQuickItem *item) {
            if (item->objectName() == QLatin1String("setChipText") && item->isVisible())
                chips << item->property("text").toString();
            for (QQuickItem *child : item->childItems())
                walk(child);
        };
        walk(window()->contentItem());
        QCOMPARE(chips, QStringList({"135 × 12", "155 × 10", "175 × 8"}));
        QCOMPARE(find("logCardTarget")->property("text").toString(),
                 QStringLiteral("135 → 155 → 175 lb · 10–12 / 8–10 / 6–8"));
        QCOMPARE(find("logCardSuggestion")->property("text").toString(),
                 QStringLiteral("Suggested next: 140 → 160 → 180 lb"));
    }

    void withNoProgramTodayOffersTheIntroAndAnEmptyProgram()
    {
        server->methodResponses["POST " + path("/programs")] = programJson();
        startOnToday();
        QTRY_VERIFY(findVisible("noProgramCard"));
        QVERIFY(findVisible("todayShowIntro"));
        click(find("todayEmptyProgram"));
        QTRY_COMPARE(lastBodyTo("POST", "/programs"), QJsonObject({{"title", "My program"}}));
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("programs-page"));
    }

    void programsButNoneActiveAsksToPickOne()
    {
        server->responses[path("/programs")] = R"({"status":"ok","data":[{"id":6,"title":"Mine","active":false,
 "starterKey":null,"days":[],"routineCount":0,"updatedAt":"2026-11-14T09:00:00Z"}]})";
        startOnToday();
        QTRY_VERIFY(findVisible("pickProgramCard"));
        QVERIFY(!findVisible("noProgramCard"));
    }

    void aRemovedExerciseIsNamedAndMarked()
    {
        server->responses[path("/today")] = todayJson(R"([{"id":511,"exerciseId":9,"sets":3,"repsMin":8,"repsMax":12,
 "targetWeight":null,"targetUnit":null,"targetSeconds":null,"targetDistance":null,"distanceUnit":null,"restSeconds":null,"note":null}])");
        startOnToday();
        QTRY_COMPARE(countVisible("todayItem"), 1);
        QCOMPARE(find("todayItemName")->property("text").toString(), QStringLiteral("Old Row"));
        QVERIFY(findVisible("todayItemGone"));
    }

    void todayRowsShowLastTimeAndTheStepUp()
    {
        server->responses[path("/today")] = todayJson(curlItemWithLast());
        startOnToday();
        QTRY_COMPARE(countVisible("todayItem"), 1);
        QCOMPARE(find("todayItemLast")->property("text").toString(), QStringLiteral("Last time 135 × 12, 12, 12"));
        QCOMPARE(find("todayItemSuggestion")->property("text").toString(), QStringLiteral("3×12 last time: try 140 lb"));
        QVERIFY(findVisible("todayTakeIt") && findVisible("todayNotYet"));
        QVERIFY(!findVisible("todayStall"));
    }

    void takingAStepUpSaysEarnedItAndRefreshesToday()
    {
        server->responses[path("/today")] = todayJson(curlItemWithLast());
        server->responses[path("/suggestions/9/accept")] = R"({"status":"ok","data":{"suggestion":{"id":9,"state":"accepted"},"programId":5}})";
        startOnToday();
        QTRY_VERIFY(findVisible("todayTakeIt"));
        const int asked = requestsTo("/today").size();
        click(find("todayTakeIt"));
        QTRY_COMPARE(requestsTo("POST", "/suggestions/9/accept").size(), 1);
        QTRY_COMPARE(find("todayNotice")->property("text").toString(), QStringLiteral("Earned it: Barbell Curl goes to 140 lb."));
        // Gold is for crowns and suggestions: the earned line is gold.
        QCOMPARE(find("todayNotice")->property("color").value<QColor>(),
                 preferences->property("goldColor").value<QColor>());
        QTRY_VERIFY(requestsTo("/today").size() > asked);
    }

    void aDoubleTapOnTakeItPostsOnce()
    {
        server->responses[path("/today")] = todayJson(curlItemWithLast());
        server->responses[path("/suggestions/9/accept")] = R"({"status":"ok","data":{"suggestion":{"id":9,"state":"accepted"},"programId":5}})";
        startOnToday();
        QTRY_VERIFY(findVisible("todayTakeIt"));
        // The reply is parked so the second tap lands while the first request is still in flight; click() waits long
        // enough for an instant reply to arrive between the taps, which would test nothing.
        server->holdNext[path("/suggestions/9/accept")] = 1;
        click(find("todayTakeIt"));
        click(find("todayTakeIt"));
        QTRY_COMPARE(requestsTo("POST", "/suggestions/9/accept").size(), 1);
        server->releaseHeld();
        QTRY_COMPARE(find("todayNotice")->property("text").toString(), QStringLiteral("Earned it: Barbell Curl goes to 140 lb."));
        QCOMPARE(requestsTo("POST", "/suggestions/9/accept").size(), 1);
    }

    void notYetLeavesTheRoutineAlone()
    {
        server->responses[path("/today")] = todayJson(curlItemWithLast());
        server->responses[path("/suggestions/9/dismiss")] = R"({"status":"ok","data":{"suggestion":{"id":9,"state":"dismissed"}}})";
        startOnToday();
        QTRY_VERIFY(findVisible("todayNotYet"));
        const int asked = requestsTo("/today").size();
        click(find("todayNotYet"));
        QTRY_COMPARE(requestsTo("POST", "/suggestions/9/dismiss").size(), 1);
        QTRY_VERIFY(requestsTo("/today").size() > asked);
        QVERIFY(requestsTo("POST", "/suggestions/9/accept").isEmpty());
        QCOMPARE(find("todayNotice")->property("text").toString(), QString());
    }

    void aStallShowsItsTipAndNotedDismissesIt()
    {
        server->responses[path("/today")] = todayJson(curlItemWithLast("stall"));
        server->responses[path("/suggestions/9/dismiss")] = R"({"status":"ok","data":{"suggestion":{"id":9,"state":"dismissed"}}})";
        startOnToday();
        QTRY_VERIFY(findVisible("todayStall"));
        QVERIFY(find("todayStall")->property("text").toString().contains(QStringLiteral("try a lighter week, or swap the exercise")));
        QVERIFY(!findVisible("todayTakeIt"));
        click(find("todayNoted"));
        QTRY_COMPARE(requestsTo("POST", "/suggestions/9/dismiss").size(), 1);
    }

    void aSuggestionSettledElsewhereSaysSo()
    {
        server->responses[path("/today")] = todayJson(curlItemWithLast());
        server->statuses[path("/suggestions/9/accept")] = 409;
        server->responses[path("/suggestions/9/accept")] = R"({"status":"closed","message":"that suggestion is no longer open"})";
        startOnToday();
        QTRY_VERIFY(findVisible("todayTakeIt"));
        click(find("todayTakeIt"));
        QTRY_COMPARE(find("todayNotice")->property("text").toString(),
                     QStringLiteral("That suggestion was already settled, maybe on another device."));
        QVERIFY(find("todayNotice")->property("color").value<QColor>() != preferences->property("goldColor").value<QColor>());
    }

    void logThisWorkoutStartsTheNextUpRoutine()
    {
        server->responses[path("/today")] = todayJson(curlItem());
        startOnToday();
        QTRY_VERIFY(findVisible("logThisWorkout"));
        click(find("logThisWorkout"));
        QTRY_COMPARE(workouts->routineId(), 51);
        QCOMPARE(nav->currentPage(), QStringLiteral("log-page"));
        QTRY_COMPARE(requestsTo("/workouts/draft").size(), 1);
        QCOMPARE(QUrlQuery(requestsTo("/workouts/draft").first()).queryItemValue("routineId"), QStringLiteral("51"));
    }

    void withNoProgramTodayStillLeadsToLogAFreeWorkout()
    {
        startOnToday();
        QTRY_VERIFY(findVisible("noProgramCard"));
        QVERIFY(findVisible("todayLogFree"));
        click(findVisible("todayLogFree"));
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("log-page"));
        QCOMPARE(workouts->routineId(), 0);
    }

    void theCrownsRowShowsTheRecentCrowns()
    {
        server->responses[path("/today")] = todayJson(curlItem(), R"("2026-11-19")",
            R"([{"exerciseId":1,"kind":"heaviest","workoutId":69,"performedOn":"2026-11-16","weight":140,"weightUnit":"lb","reps":8,
                "seconds":null,"distance":null,"distanceUnit":null,"estimate":null,"estimateUnit":null}])");
        startOnToday();
        QTRY_VERIFY(findVisible("crownsRow"));
        QCOMPARE(countVisible("crownCard"), 1);
        QCOMPARE(find("crownCard")->property("name").toString(), QStringLiteral("Barbell Curl"));
        QCOMPARE(find("crownCard")->property("record").toString(), QStringLiteral("140 lb × 8"));
        QCOMPARE(find("crownCard")->property("when").toString(), QStringLiteral("New crown · Mon"));
    }

    void noCrownsNoRow()
    {
        server->responses[path("/today")] = todayJson(curlItem());
        startOnToday();
        QTRY_VERIFY(findVisible("nextUpCard"));
        QVERIFY(!findVisible("crownsRow"));
    }

    void todaySaysWhenSomethingWasChangedElsewhere()
    {
        // Milestone 1's carried item: Today shows the "changed elsewhere" notice itself.
        server->responses[path("/today")] = todayJson(curlItem());
        server->statuses[path("/programs/5")] = 404;
        startOnToday();
        QTRY_VERIFY(findVisible("nextUpCard"));
        programs->open(5);
        QTRY_COMPARE(find("todayNotice")->property("text").toString(),
                     QStringLiteral("That was changed or removed on another device, so it's been closed here."));
        QVERIFY(programs->goneNotice().isEmpty());
    }

    void todayFitsTheNarrowestWindowAndALongNameWraps()
    {
        server->responses[path("/exercises")] =
            "{\"status\":\"ok\",\"data\":[" + sandbag(900, "Dumbbell Seated One-Leg Calf Raise") + "]}";
        server->responses[path("/today")] = todayJson(R"([{"id":513,"exerciseId":900,"sets":3,"repsMin":null,"repsMax":null,
 "targetWeight":null,"targetUnit":null,"targetSeconds":600,"targetDistance":1.5,"distanceUnit":"km","restSeconds":null,"note":null}])");
        startOnToday();
        window()->resize(1100, 700);
        QTRY_COMPARE(countVisible("todayItem"), 1);
        QTRY_COMPARE(find("todayItemName")->property("text").toString(), QStringLiteral("Dumbbell Seated One-Leg Calf Raise"));
        settle();
        QQuickItem *main = find("todayMain");
        QQuickItem *side = find("todaySide");
        QVERIFY(main && side);
        // The side column keeps its 360px and the main column keeps at least 480px; nothing scrolls sideways.
        QTRY_VERIFY(main->width() >= 480);
        QCOMPARE(side->width(), qreal(360));
        QVERIFY(side->mapToScene(QPointF(0, 0)).x() >= main->mapToScene(QPointF(main->width(), 0)).x());
        QVERIFY(side->mapToScene(QPointF(side->width(), 0)).x() <= window()->width());
        QVERIFY(main->property("contentWidth").toReal() <= main->width());
        // The long name wraps to at most two lines, inside its card, above the target.
        QQuickItem *card = find("todayItem");
        QQuickItem *name = find("todayItemName");
        QQuickItem *target = find("todayItemTarget");
        QVERIFY(name->property("lineCount").toInt() <= 2);
        const QRectF cardBox(card->mapToScene(QPointF(0, 0)), card->size());
        const QRectF nameBox(name->mapToScene(QPointF(0, 0)), name->size());
        QVERIFY(cardBox.contains(nameBox));
        QVERIFY(nameBox.bottom() <= target->mapToScene(QPointF(0, 0)).y());
    }

    void todayPictureAndPlaceholderFill()
    {
        // Kettlebell Halo (id 5) has no pictures.
        server->responses[path("/today")] = todayJson(R"([{"id":512,"exerciseId":5,"sets":3,"repsMin":8,"repsMax":12,
 "targetWeight":null,"targetUnit":null,"targetSeconds":null,"targetDistance":null,"distanceUnit":null,"restSeconds":null,"note":null}])");
        startOnToday();
        QTRY_COMPARE(countVisible("todayItem"), 1);
        settle();
        QQuickItem *card = find("todayItem");
        QQuickItem *frame = find("todayItemPicture");
        QVERIFY(frame);
        QCOMPARE(frame->width(), qreal(220));
        QVERIFY(frame->height() >= 146);                       // 3:2 at least: 220 × 2/3
        QCOMPARE(frame->height(), card->height() - 2);         // the picture fills the card's left side
        QVERIFY(findIn(frame, "picturePlaceholder", true));
        window()->resize(2560, 1440);
        QTRY_COMPARE(find("todayItemPicture")->width(), qreal(286));   // 220 × 1.3
    }

    void theCardsGoTwoAcrossOnAWideWindow()
    {
        server->responses[path("/today")] = todayJson(curlItems(2));
        startOnToday();
        QTRY_COMPARE(countVisible("todayItem"), 2);
        settle();
        QList<QQuickItem *> cards = visibleItems("todayItem");
        // 1600 wide: the main column is about 1020px, under 1100, so one column.
        QCOMPARE(cards[0]->x(), cards[1]->x());
        QVERIFY(cards[1]->y() > cards[0]->y());
        window()->resize(2560, 1440);
        QTRY_VERIFY(visibleItems("todayItem")[1]->x() > visibleItems("todayItem")[0]->x());
        cards = visibleItems("todayItem");
        QCOMPARE(cards[0]->y(), cards[1]->y());
    }

    void theSideColumnStaysWhileTheCardsScroll()
    {
        server->responses[path("/today")] = todayJson(curlItems(6));
        startOnToday();
        window()->resize(1100, 700);
        QTRY_COMPARE(countVisible("todayItem"), 6);
        settle();
        QQuickItem *main = find("todayMain");
        QQuickItem *log = find("logThisWorkout");
        QVERIFY(main && log);
        QVERIFY(main->property("contentHeight").toReal() > main->height());
        // Log this workout is the side column's own, full width.
        QCOMPARE(log->width(), find("todaySide")->width());
        // Positions are taken inside their own columns, so the page's fade-in slide does not matter.
        QQuickItem *side = find("todaySide");
        const qreal logY = log->mapToItem(side, QPointF(0, 0)).y();
        const qreal cardY = find("todayItem")->mapToItem(main, QPointF(0, 0)).y();
        main->setProperty("contentY", 200);
        settle();
        QCOMPARE(log->mapToItem(side, QPointF(0, 0)).y(), logY);
        QVERIFY(find("todayItem")->mapToItem(main, QPointF(0, 0)).y() < cardY);
    }

    void aCardWithAnOpenSuggestionHasTheGoldBorder()
    {
        server->responses[path("/today")] = todayJson(curlItemWithLast());
        startOnToday();
        QTRY_VERIFY(findVisible("todayTakeIt"));
        auto borderOf = [](QQuickItem *item) {
            return qvariant_cast<QObject *>(item->property("border"))->property("color").value<QColor>();
        };
        QCOMPARE(borderOf(find("todayItem")), preferences->property("goldColor").value<QColor>());
        // The suggestion sits at the card's foot, under the name.
        QVERIFY(find("todayTakeIt")->mapToScene(QPointF(0, 0)).y() > find("todayItemName")->mapToScene(QPointF(0, 0)).y());
    }

    void withNoProgramTheTwoChoicesSitSideBySideAndTheWeekStillShows()
    {
        startOnToday();
        QTRY_VERIFY(findVisible("noProgramCard"));
        settle();
        QQuickItem *intro = find("todayShowIntro");
        QQuickItem *empty = find("todayEmptyProgram");
        QQuickItem *log = findVisible("todayLogFree");
        QVERIFY(intro && empty && log);
        QCOMPARE(intro->mapToScene(QPointF(0, 0)).y(), empty->mapToScene(QPointF(0, 0)).y());
        QVERIFY(empty->mapToScene(QPointF(0, 0)).x() > intro->mapToScene(QPointF(intro->width(), 0)).x());
        QVERIFY(log->mapToScene(QPointF(0, 0)).y() > intro->mapToScene(QPointF(0, intro->height())).y());
        QVERIFY(findVisible("weekStrip"));
        QVERIFY(!findVisible("logThisWorkout"));
        click(intro);
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("intro-page"));
    }

    static QByteArray twoPrograms()
    {
        return R"({"status":"ok","data":[
 {"id":5,"title":"Upper/Lower","active":true,"starterKey":"upperLower","schedule":"rotation","days":[{"weekday":0,"routineId":null},{"weekday":1,"routineId":null},{"weekday":3,"routineId":null},{"weekday":4,"routineId":null}],"routineCount":2,"updatedAt":"2026-11-15T09:00:00Z"},
 {"id":6,"title":"Mine","active":false,"starterKey":null,"schedule":"rotation","days":[],"routineCount":0,"updatedAt":"2026-11-14T09:00:00Z"}]})";
    }

    void startOnPrograms(const QByteArray &program = QByteArray())
    {
        server->responses[path("/programs")] = twoPrograms();
        server->responses[path("/programs/5")] = program.isEmpty() ? programJson() : program;
        start();
        QTRY_VERIFY(findVisible("todayPage"));
        nav->navigateTo("programs-page");
        QTRY_VERIFY(findVisible("programsPage"));
        QTRY_COMPARE(countVisible("routineRow"), 2);
    }

    // Upper/Lower on set days: Upper on Monday and Thursday, Lower on Tuesday and Friday.
    static QByteArray daysProgramJson()
    {
        QByteArray program = programJson();
        program.replace(R"("schedule":"rotation","days":[{"weekday":0,"routineId":null},{"weekday":1,"routineId":null},{"weekday":3,"routineId":null},{"weekday":4,"routineId":null}])",
                        R"("schedule":"days","days":[{"weekday":0,"routineId":50},{"weekday":1,"routineId":51},{"weekday":3,"routineId":50},{"weekday":4,"routineId":51}])");
        return program;
    }

    // ---- Log a workout ----

    static QByteArray draftJson()
    {
        return QByteArray(R"({"status":"ok","data":{"routineId":51,"title":"Lower","programId":5,"items":)")
               + curlItemWithLast() + "}}";
    }

    static QByteArray savedJson(const char *crowns = "[]", int id = 70)
    {
        return QByteArray(R"({"status":"ok","data":{"workout":{"id":)") + QByteArray::number(id)
               + R"(,"performedOn":"2026-11-17","routineId":51,"title":"Lower","note":null,"exercises":[
 {"exerciseId":1,"itemId":510,"measure":"weight_reps","note":null,"sets":[
  {"warmup":false,"weight":140,"weightUnit":"lb","reps":8,"seconds":null,"distance":null,"distanceUnit":null}]}]},
 "crowns":)" + crowns + R"(,"suggestions":[],"nextUp":{"routineId":50,"title":"Upper"}}})";
    }

    static QByteArray pastJson(const char *routine = R"("routineId":51,"title":"Lower")", int exerciseId = 1)
    {
        return QByteArray(R"({"status":"ok","data":{"id":70,"clientId":"0f8fad5b-d9cb-469f-a165-70867728950e",
 "performedOn":"2026-11-16","programId":5,)") + routine + R"(,"note":"felt strong","exercises":[
 {"exerciseId":)" + QByteArray::number(exerciseId) + R"(,"itemId":null,"measure":"weight_reps","note":null,"sets":[
  {"warmup":false,"weight":135,"weightUnit":"lb","reps":10,"seconds":null,"distance":null,"distanceUnit":null}]}]}})";
    }

    // Today with the curl next up, then Log this workout: the page filled from the draft.
    void startLogging()
    {
        server->responses[path("/today")] = todayJson(curlItemWithLast());
        server->responses[path("/workouts/draft")] = draftJson();
        server->methodResponses["POST " + path("/workouts")] = savedJson();
        startOnToday();
        QTRY_VERIFY(findVisible("logThisWorkout"));
        click(find("logThisWorkout"));
        QTRY_VERIFY(findVisible("logPage"));
        QTRY_COMPARE(countVisible("setChip"), 3);
    }

    // As startLogging, on a set-days program: Today's answer says so, and the date then picks the routine.
    void startLoggingOnSetDays()
    {
        server->responses[path("/today")] = todayDaysJson(curlItemWithLast(), false, R"({"routineId":51,"title":"Lower"})",
                                                          R"({"routineId":51,"title":"Lower")", R"("2026-11-17")");
        server->responses[path("/workouts/draft")] = draftJson();
        server->methodResponses["POST " + path("/workouts")] = savedJson();
        startOnToday();
        QTRY_VERIFY(findVisible("logThisWorkout"));
        click(find("logThisWorkout"));
        QTRY_VERIFY(findVisible("logPage"));
        QTRY_COMPARE(countVisible("setChip"), 3);
    }

    static QByteArray upperDraftJson()
    {
        return R"({"status":"ok","data":{"routineId":50,"title":"Upper","programId":5,"leftOut":0,"items":[]}})";
    }

    void startEditing(const QByteArray &past = pastJson())
    {
        server->responses[path("/workouts/70")] = past;
        server->methodResponses["PUT " + path("/workouts/70")] = savedJson();
        server->methodResponses["DELETE " + path("/workouts/70")] = R"({"status":"ok","data":{"deleted":70,"nextUp":null}})";
        startOnToday();
        workouts->open(70);
        nav->navigateTo("log-page");
        QTRY_VERIFY(findVisible("logPage"));
        QTRY_COMPARE(countVisible("setChip"), 1);
    }

    void aHiddenExerciseLeftOutOfTheDraftIsSaidSo()
    {
        server->responses[path("/today")] = todayJson(curlItemWithLast());
        server->responses[path("/workouts/draft")] =
            QByteArray(R"({"status":"ok","data":{"routineId":51,"title":"Lower","programId":5,"leftOut":1,"items":)")
            + curlItemWithLast() + "}}";
        startOnToday();
        QTRY_VERIFY(findVisible("logThisWorkout"));
        click(find("logThisWorkout"));
        QTRY_VERIFY(findVisible("logLeftOut"));
        QCOMPARE(find("logLeftOut")->property("text").toString(),
                 QStringLiteral("1 exercise in this routine has left the catalog, so it isn't here. Swap it in the routine editor."));
        QCOMPARE(countVisible("logCard"), 1);
    }

    void aRoutineWhoseEveryItemWasLeftOutDoesNotSayTheWorkoutIsFree()
    {
        server->responses[path("/today")] = todayJson(curlItemWithLast());
        server->responses[path("/workouts/draft")] =
            QByteArray(R"({"status":"ok","data":{"routineId":51,"title":"Lower","programId":5,"leftOut":1,"items":[]}})");
        startOnToday();
        QTRY_VERIFY(findVisible("logThisWorkout"));
        click(find("logThisWorkout"));
        QTRY_VERIFY(findVisible("logLeftOut"));
        QVERIFY(!findVisible("logEmpty"));
        QCOMPARE(countVisible("logCard"), 0);
    }

    void aDraftWithNothingLeftOutSaysNothing()
    {
        startLogging();
        QVERIFY(!findVisible("logLeftOut"));
    }

    void theLogPageFillsFromTheDraft()
    {
        startLogging();
        QCOMPARE(countVisible("logCard"), 1);
        QCOMPARE(find("logCardName")->property("text").toString(), QStringLiteral("Barbell Curl"));
        QCOMPARE(find("logCardTarget")->property("text").toString(), QStringLiteral("3 × 8–12 · 135 lb"));
        QCOMPARE(find("setChipText")->property("text").toString(), QStringLiteral("135 × 12"));
        QCOMPARE(find("logCardSuggestion")->property("text").toString(), QStringLiteral("Suggested next: 140 lb"));
        QCOMPARE(find("logRoutine")->property("text").toString(), QStringLiteral("Next up: Lower"));
        QCOMPARE(find("logDate")->property("text").toString(), QStringLiteral("Today · Tue 17 Nov"));
        QCOMPARE(find("logSummary")->property("text").toString(), QStringLiteral("3 sets · 1 exercise"));
        QVERIFY(!findVisible("logMore"));   // Delete lives in the ⋯ menu, which shows only for a past workout
    }

    void aChipEditsInPlaceAndSaveSendsTheWorkout()
    {
        startLogging();
        click(find("setChip"));
        QTRY_VERIFY(findVisible("setEditor"));
        replaceText("editReps", "10");
        QTRY_VERIFY(!findVisible("setEditor"));
        QCOMPARE(find("setChipText")->property("text").toString(), QStringLiteral("135 × 10"));
        click(find("logSave"));
        QTRY_COMPARE(requestsTo("POST", "/workouts").size(), 1);
        const QJsonObject body = lastBodyTo("POST", "/workouts");
        QCOMPARE(body.value("clientId").toString().size(), 36);
        QCOMPARE(body.value("performedOn").toString(), QStringLiteral("2026-11-17"));
        QCOMPARE(body.value("routineId").toInt(), 51);
        const QJsonObject curl = body.value("exercises").toArray().first().toObject();
        QCOMPARE(curl.value("itemId").toInt(), 510);
        QCOMPARE(curl.value("sets").toArray().size(), 3);
        QCOMPARE(curl.value("sets").toArray().first().toObject().value("reps").toInt(), 10);
        QCOMPARE(curl.value("sets").toArray().first().toObject().value("seconds").type(), QJsonValue::Null);
    }

    void theResultCardShowsTheCrownsAndDoneGoesToToday()
    {
        startLogging();
        const int asked = requestsTo("/today").size();
        server->methodResponses["POST " + path("/workouts")] = savedJson(
            R"([{"exerciseId":1,"kind":"heaviest","workoutId":70,"performedOn":"2026-11-17","weight":140,"weightUnit":"lb",
                "reps":8,"seconds":null,"distance":null,"distanceUnit":null,"estimate":null,"estimateUnit":null}])");
        click(find("logSave"));
        QTRY_VERIFY(findVisible("resultCard"));
        QCOMPARE(find("resultTitle")->property("text").toString(), QStringLiteral("New crown"));
        QCOMPARE(find("resultCrown")->property("text").toString(), QStringLiteral("New crown: Barbell Curl 140 lb × 8"));
        QCOMPARE(find("resultSummary")->property("text").toString(), QStringLiteral("Lower is logged. 1 set, 1 exercise."));
        QCOMPARE(find("resultNextUp")->property("text").toString(), QStringLiteral("Upper"));
        click(find("resultDone"));
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("today-page"));
        QTRY_VERIFY(requestsTo("/today").size() > asked);
    }

    void aPlainWorkoutIsLogged()
    {
        startLogging();
        click(find("logSave"));
        QTRY_VERIFY(findVisible("resultCard"));
        QCOMPARE(find("resultTitle")->property("text").toString(), QStringLiteral("Logged"));
        QVERIFY(!findVisible("resultCrown"));
        QVERIFY(findVisible("resultCrownIcon"));
    }

    void plusAddsASetAndAWarmUpIsSent()
    {
        startLogging();
        click(find("logAddSet"));
        QTRY_COMPARE(countVisible("setChip"), 4);
        click(find("setChip"));
        QTRY_VERIFY(findVisible("setEditor"));
        click(find("editWarmup"));
        click(find("editDone"));
        QTRY_VERIFY(!findVisible("setEditor"));
        click(find("logSave"));
        QTRY_COMPARE(requestsTo("POST", "/workouts").size(), 1);
        const QJsonArray sets = lastBodyTo("POST", "/workouts").value("exercises").toArray().first().toObject().value("sets").toArray();
        QCOMPARE(sets.size(), 4);
        QVERIFY(sets.first().toObject().value("warmup").toBool());
        QVERIFY(!sets.last().toObject().value("warmup").toBool());
    }

    void aMissingWeightIsCaughtBeforeSending()
    {
        startOnToday();
        workouts->startNew(0);
        nav->navigateTo("log-page");
        QTRY_VERIFY(findVisible("logEmpty"));
        QCOMPARE(find("logRoutine")->property("text").toString(), QStringLiteral("Free workout"));
        click(find("logAddExercise"));
        QTRY_VERIFY(findVisible("exercisePicker"));
        QTRY_VERIFY(findVisible("pickerRow") && findVisible("pickerRow")->height() > 0);
        click(findVisible("pickerRow"));
        QTRY_COMPARE(countVisible("logCard"), 1);
        QCOMPARE(find("setChipText")->property("text").toString(), QStringLiteral("— × —"));
        click(find("logSave"));
        QTRY_COMPARE(find("logProblem")->property("text").toString(), QStringLiteral("A weight is 0 to 2,000, with its unit"));
        QTRY_VERIFY(findVisible("setEditor"));
        QVERIFY(requestsTo("POST", "/workouts").isEmpty());
    }

    void anOfflineSaveKeepsTheCards()
    {
        // Review focus 3: refused while out of reach, the cards stay; the second Save sends the same clientId.
        startLogging();
        click(find("setChip"));
        QTRY_VERIFY(findVisible("setEditor"));
        replaceText("editReps", "9");
        goOffline();
        click(find("logSave"));
        QTRY_VERIFY_WITH_TIMEOUT(find("logProblem")->property("text").toString()
                                 == QStringLiteral("Can't reach Pride right now. Nothing was lost; try again."), 10000);
        QCOMPARE(countVisible("setChip"), 3);
        QCOMPARE(find("setChipText")->property("text").toString(), QStringLiteral("135 × 9"));
        QVERIFY(!workouts->busy());
        api->setBases(QString(), QStringLiteral("http://127.0.0.1:%1/api/pride").arg(server->serverPort()));
        click(find("logSave"));
        QTRY_VERIFY(findVisible("resultCard"));
        QCOMPARE(requestsTo("POST", "/workouts").size(), 1);   // the first never reached this server
        QCOMPARE(lastBodyTo("POST", "/workouts").value("exercises").toArray().first().toObject()
                     .value("sets").toArray().first().toObject().value("reps").toInt(), 9);
    }

    void aResendAfterARefusalKeepsItsClientId()
    {
        startLogging();
        server->queuedStatuses[path("/workouts")] = {500};
        server->queued[path("/workouts")] = {R"({"status":"error","message":"server error"})"};
        click(find("logSave"));
        QTRY_COMPARE(find("logProblem")->property("text").toString(), QStringLiteral("Pride couldn't do that just now. Try again."));
        click(find("logSave"));
        QTRY_VERIFY(findVisible("resultCard"));
        QList<QString> ids;
        for (int i = 0; i < server->requests.size(); ++i)
            if (server->methods[i] == "POST" && server->requests[i].path() == path("/workouts"))
                ids << QJsonDocument::fromJson(server->bodies[i]).object().value("clientId").toString();
        QCOMPARE(ids.size(), 2);
        QCOMPARE(ids.first(), ids.last());
    }

    void anotherRoutineReplacesTheCards()
    {
        server->responses[path("/routines")] = R"({"status":"ok","data":[
 {"id":51,"title":"Lower","programId":5,"programTitle":"Upper/Lower","active":true},
 {"id":50,"title":"Upper","programId":5,"programTitle":"Upper/Lower","active":true}]})";
        startLogging();
        server->responses[path("/workouts/draft")] = R"({"status":"ok","data":{"routineId":50,"title":"Upper","programId":5,"items":[]}})";
        click(find("logRoutine"));
        QTRY_VERIFY(findVisible("routineOption-50"));
        click(find("routineOption-50"));
        QTRY_COMPARE(workouts->routineId(), 50);
        QTRY_COMPARE(countVisible("logCard"), 0);
        QCOMPARE(find("logRoutine")->property("text").toString(), QStringLiteral("Upper"));
    }

    void theDateStepsBackAndNotPastToday()
    {
        startLogging();
        QVERIFY(!find("logDayForward")->property("enabled").toBool());
        click(find("logDayBack"));
        QTRY_COMPARE(find("logDate")->property("text").toString(), QStringLiteral("Yesterday · Mon 16 Nov"));
        QVERIFY(find("logDayForward")->property("enabled").toBool());
        click(find("logSave"));
        QTRY_COMPARE(lastBodyTo("POST", "/workouts").value("performedOn").toString(), QStringLiteral("2026-11-16"));
    }

    void onSetDaysMovingTheDateTakesThatDaysRoutine()
    {
        startLoggingOnSetDays();
        server->responses[path("/workouts/draft")] = upperDraftJson();
        click(find("logDayBack"));
        QTRY_COMPARE(workouts->routineId(), 50);
        const QUrl asked = requestsTo("/workouts/draft").last();
        QCOMPARE(QUrlQuery(asked).queryItemValue("date"), QStringLiteral("2026-11-16"));
        QVERIFY(!QUrlQuery(asked).hasQueryItem("routineId"));
        QTRY_COMPARE(countVisible("logCard"), 0);
        QCOMPARE(find("logRoutine")->property("text").toString(), QStringLiteral("Upper"));
        QCOMPARE(find("logDate")->property("text").toString(), QStringLiteral("Yesterday · Mon 16 Nov"));
    }

    void aRoutinePickedByHandStaysWhenTheDateMoves()
    {
        server->responses[path("/routines")] = R"({"status":"ok","data":[
 {"id":51,"title":"Lower","programId":5,"programTitle":"Upper/Lower","active":true},
 {"id":50,"title":"Upper","programId":5,"programTitle":"Upper/Lower","active":true}]})";
        startLoggingOnSetDays();
        server->responses[path("/workouts/draft")] = upperDraftJson();
        click(find("logRoutine"));
        QTRY_VERIFY(findVisible("routineOption-50"));
        const int before = requestsTo("/workouts/draft").size();
        click(find("routineOption-50"));
        QTRY_COMPARE(workouts->routineId(), 50);
        QTRY_COMPARE(requestsTo("/workouts/draft").size(), before + 1);
        const int asked = requestsTo("/workouts/draft").size();
        click(find("logDayBack"));
        QTRY_COMPARE(find("logDate")->property("text").toString(), QStringLiteral("Yesterday · Mon 16 Nov"));
        QTest::qWait(300);
        QCOMPARE(requestsTo("/workouts/draft").size(), asked);
        QCOMPARE(workouts->routineId(), 50);
    }

    void changedCardsStayWhenTheDateMoves()
    {
        startLoggingOnSetDays();
        server->responses[path("/workouts/draft")] = upperDraftJson();
        click(find("logAddSet"));
        QTRY_COMPARE(countVisible("setChip"), 4);
        const int asked = requestsTo("/workouts/draft").size();
        click(find("logDayBack"));
        QTest::qWait(300);
        QCOMPARE(requestsTo("/workouts/draft").size(), asked);
        QCOMPARE(countVisible("setChip"), 4);
    }

    void inRotationTheDateNeverChangesTheRoutine()
    {
        startLogging();
        const int asked = requestsTo("/workouts/draft").size();
        click(find("logDayBack"));
        QTRY_COMPARE(find("logDate")->property("text").toString(), QStringLiteral("Yesterday · Mon 16 Nov"));
        QTest::qWait(300);
        QCOMPARE(requestsTo("/workouts/draft").size(), asked);
        QCOMPARE(workouts->routineId(), 51);
    }

    void editingAnOldWorkoutOnSetDaysKeepsItsOwnRoutine()
    {
        // Review focus 5: an old workout keeps its own routine when its date moves; only a new workout's date picks
        // the date's routine, and nothing it holds is replaced by a draft.
        server->responses[path("/today")] = todayDaysJson(curlItemWithLast(), false, R"({"routineId":51,"title":"Lower"})",
                                                          R"({"routineId":51,"title":"Lower")", R"("2026-11-17")");
        // The old workout is Upper; the date's own routine (and Today's) is Lower, so the text tells them apart.
        startEditing(pastJson(R"("routineId":50,"title":"Upper")"));
        const int asked = requestsTo("/workouts/draft").size();
        click(find("logDayBack"));
        QTRY_COMPARE(find("logDate")->property("text").toString(), QStringLiteral("Sun 15 Nov"));
        QTest::qWait(300);
        QCOMPARE(requestsTo("/workouts/draft").size(), asked);
        QCOMPARE(find("logRoutine")->property("text").toString(), QStringLiteral("Upper"));
        QCOMPARE(countVisible("setChip"), 1);
    }

    void theResultCardWordsARampsStepUp()
    {
        server->responses[path("/today")] = todayJson(rampCurlItem());
        server->responses[path("/workouts/draft")] =
            QByteArray(R"({"status":"ok","data":{"routineId":51,"title":"Lower","programId":5,"items":)")
            + rampCurlItem() + "}}";
        QByteArray saved = savedJson();
        saved.replace(R"("suggestions":[])",
                      R"("suggestions":[{"id":12,"itemId":510,"kind":"increase","weight":null,"unit":"lb","repsMin":null,)"
                      R"("repsMax":null,"seconds":null,"shift":5,"repsShift":null,"basedOn":70,"state":"open"}])");
        server->methodResponses["POST " + path("/workouts")] = saved;
        startOnToday();
        QTRY_VERIFY(findVisible("logThisWorkout"));
        click(find("logThisWorkout"));
        QTRY_COMPARE(countVisible("setChip"), 3);
        click(find("logSave"));
        QTRY_VERIFY(findVisible("resultSuggestion"));
        QCOMPARE(find("resultSuggestion")->property("text").toString(),
                 QStringLiteral("Barbell Curl: try 140 → 160 → 180 lb next time"));
    }

    void savingRefreshesTodayTheHistoryAndTheRecords()
    {
        startLogging();
        const int today = requestsTo("/today").size();
        click(find("logSave"));
        QTRY_VERIFY(findVisible("resultCard"));
        QTRY_VERIFY(requestsTo("/today").size() > today);
        QTRY_VERIFY(!requestsTo("GET", "/workouts").isEmpty());
        QTRY_VERIFY(!requestsTo("/records").isEmpty());
    }

    void aPastWorkoutOpensForEditingAndSavesWithPut()
    {
        startEditing();
        QCOMPARE(find("logTitle")->property("text").toString(), QStringLiteral("Edit a workout"));
        QCOMPARE(find("logDate")->property("text").toString(), QStringLiteral("Yesterday · Mon 16 Nov"));
        QCOMPARE(find("logRoutine")->property("text").toString(), QStringLiteral("Lower"));
        QVERIFY(!find("logRoutine")->property("enabled").toBool());
        QCOMPARE(find("logNote")->property("text").toString(), QStringLiteral("felt strong"));
        QVERIFY(findVisible("logMore"));
        click(find("logSave"));
        QTRY_COMPARE(requestsTo("PUT", "/workouts/70").size(), 1);
        QVERIFY(requestsTo("POST", "/workouts").isEmpty());
        QTRY_VERIFY(findVisible("resultCard"));
        click(find("resultDone"));
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("progress-page"));
    }

    void anEditOfAWorkoutWhoseRoutineIsGoneStillOpens()
    {
        // Review focus 5: the routine was deleted and the exercise has left the catalog; history keeps both.
        startEditing(pastJson(R"("routineId":null,"title":null)", 9));
        QCOMPARE(find("logRoutine")->property("text").toString(), QStringLiteral("Free workout"));
        QCOMPARE(find("logCardName")->property("text").toString(), QStringLiteral("Old Row"));
    }

    void deletingAWorkoutAsksFirstThenReturnsToProgressAndRefreshesToday()
    {
        // Review focus 4.
        startEditing();
        QTRY_VERIFY(find("logMore")->property("enabled").toBool());
        click(find("logMore"));
        QTRY_VERIFY(moreItem("logMore", "logDelete"));
        pick(moreItem("logMore", "logDelete"));
        QTRY_VERIFY(findVisible("confirmDialog"));
        QVERIFY(requestsTo("DELETE", "/workouts/70").isEmpty());
        const int today = requestsTo("/today").size();
        click(find("confirmYes"));
        QTRY_COMPARE(requestsTo("DELETE", "/workouts/70").size(), 1);
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("progress-page"));
        QTRY_VERIFY(requestsTo("/today").size() > today);
    }

    void aPastWorkoutThatCannotBeOpenedSaysSoAndKeepsSaveOff()
    {
        // Controller's ruling: no save without the workout's own data.
        server->statuses[path("/workouts/70")] = 404;
        server->responses[path("/workouts/70")] = R"({"status":"error","message":"not found"})";
        startOnToday();
        workouts->open(70);
        nav->navigateTo("log-page");
        QTRY_VERIFY(findVisible("logPage"));
        QTRY_COMPARE(find("logProblem")->property("text").toString(),
                     QStringLiteral("That's gone: it was changed or removed somewhere else."));
        QVERIFY(!find("logSave")->property("enabled").toBool());
    }

    // ---- Log a workout: the facelift (spec §3) ----

    void logCardsHaveBigPicturesAndGrowWithTheSizeStep()
    {
        startLogging();
        QQuickItem *card = findVisible("logCard");
        QQuickItem *picture = findIn(card, "logCardPicture");
        QVERIFY(picture);
        QCOMPARE(qRound(picture->width()), 132);
        QCOMPARE(qRound(picture->height()), 88);
        QCOMPARE(find("logGrid")->property("columns").toInt(), 2);
        window()->resize(2560, 1440);
        QTRY_COMPARE(qRound(picture->width()), 172);          // 132 * 1.3
        QTRY_COMPARE(find("logGrid")->property("columns").toInt(), 3);
    }

    void aLongNameWrapsInsideItsLogCardAtTheNarrowestWindow()
    {
        // Review focus 2 and 3: at 1100px wide the name wraps to two lines at most, inside its card, clear of ×,
        // and nothing scrolls sideways.
        QByteArray changed = catalogJson();
        changed.replace("\"name\":\"Barbell Curl\"", "\"name\":\"Dumbbell Seated One-Leg Calf Raise\"");
        server->responses[path("/catalog")] = changed;
        startLogging();
        window()->resize(1100, 700);
        settle();
        QQuickItem *card = findVisible("logCard");
        QQuickItem *name = findIn(card, "logCardName");
        QQuickItem *remove = findIn(card, "logCardRemove");
        QVERIFY(name && remove);
        QTRY_COMPARE(name->property("text").toString(), QStringLiteral("Dumbbell Seated One-Leg Calf Raise"));
        QVERIFY(name->property("lineCount").toInt() <= 2);
        const QRectF inCard = name->mapRectToItem(card, QRectF(0, 0, name->width(), name->height()));
        QVERIFY(inCard.left() >= 0 && inCard.right() <= card->width());
        QVERIFY(inCard.top() >= 0 && inCard.bottom() <= card->height());
        QVERIFY(name->mapToScene(QPointF(name->width(), 0)).x() <= remove->mapToScene(QPointF(0, 0)).x());
        QQuickItem *scroll = find("logScroll");
        QVERIFY(scroll->property("contentWidth").toReal() <= scroll->width());
        QVERIFY(card->mapToScene(QPointF(card->width(), 0)).x() <= window()->width());
    }

    void aNoPictureExerciseFillsItsLogCardSlot()
    {
        // Review focus 4: Kettlebell Halo (5) has no pictures; the placeholder frame keeps the slot's full size.
        startEditing(pastJson(R"("routineId":51,"title":"Lower")", 5));
        QQuickItem *picture = findIn(findVisible("logCard"), "logCardPicture");
        QVERIFY(picture);
        QCOMPARE(qRound(picture->width()), 132);
        QCOMPARE(qRound(picture->height()), 88);
        QQuickItem *placeholder = findIn(picture, "picturePlaceholder");
        QVERIFY(placeholder && placeholder->isVisible());
        QVERIFY(!findIn(picture, "picture")->isVisible());
    }

    void theDateAndTheRoutineSitSideBySideWithTheHintUnder()
    {
        startLogging();
        settle();
        QQuickItem *date = findVisible("logDateControl");
        QQuickItem *routine = findVisible("logRoutine");
        QQuickItem *hint = findVisible("logHint");
        QVERIFY(date && routine && hint);
        const QPointF d = date->mapToScene(QPointF(0, 0));
        const QPointF r = routine->mapToScene(QPointF(0, 0));
        QCOMPARE(qRound(r.y()), qRound(d.y()));
        QVERIFY(r.x() >= d.x() + date->width());
        QVERIFY(hint->mapToScene(QPointF(0, 0)).y() >= d.y() + date->height());
        QCOMPARE(routine->property("label").toString(), QStringLiteral("Routine"));
        QCOMPARE(hint->property("text").toString(),
                 QStringLiteral("Filled from your targets and last time. Change what differed."));
    }

    void aFreeWorkoutsEmptyAreaOpensThePicker()
    {
        startOnToday();
        workouts->startNew(0);
        nav->navigateTo("log-page");
        QTRY_VERIFY(findVisible("logEmpty"));
        QQuickItem *empty = find("logEmpty");
        QCOMPARE(empty->property("text").toString(), QStringLiteral("A free workout. Add the exercises you did."));
        QVERIFY(empty->height() >= 200);
        QVERIFY(!findVisible("logAddExerciseCard"));
        click(empty);
        QTRY_VERIFY(findVisible("exercisePicker"));
    }

    void theDashedAddCardFollowsTheLastCardAndAdds()
    {
        startLogging();
        settle();
        QQuickItem *card = findVisible("logCard");
        QQuickItem *add = findVisible("logAddExerciseCard");
        QVERIFY(add);
        QVERIFY(add->mapToScene(QPointF(0, 0)).y() >= card->mapToScene(QPointF(0, card->height())).y());
        click(add);
        QTRY_VERIFY(findVisible("exercisePicker"));
        QTRY_VERIFY(findVisible("pickerRow") && findVisible("pickerRow")->height() > 0);
        click(findVisible("pickerRow"));
        QTRY_COMPARE(countVisible("logCard"), 2);
    }

    void aChangedChipFlashesAndChipsAreBigger()
    {
        startLogging();
        QCOMPARE(find("setChipText")->property("font").value<QFont>().pixelSize(), 15);
        QCOMPARE(find("setChip")->property("flashes").toInt(), 0);
        click(find("setChip"));
        QTRY_VERIFY(findVisible("setEditor"));
        replaceText("editReps", "10");
        QTRY_VERIFY(!findVisible("setEditor"));
        QCOMPARE(find("setChip")->property("flashes").toInt(), 1);
        // Done with nothing changed: the chip that comes back does not flash.
        click(find("setChip"));
        QTRY_VERIFY(findVisible("setEditor"));
        click(find("editDone"));
        QTRY_VERIFY(!findVisible("setEditor"));
        QCOMPARE(find("setChip")->property("flashes").toInt(), 0);
    }

    void theResultCardIsBigWithPicturesAndNextUpsStrip()
    {
        startLogging();
        QByteArray saved = savedJson(
            R"([{"exerciseId":1,"kind":"heaviest","workoutId":70,"performedOn":"2026-11-17","weight":140,"weightUnit":"lb",
                "reps":8,"seconds":null,"distance":null,"distanceUnit":null,"estimate":null,"estimateUnit":null}])");
        // Next up is Lower, the routine Today's refreshed answer holds, so its pictures are known.
        saved.replace(R"("nextUp":{"routineId":50,"title":"Upper"})", R"("nextUp":{"routineId":51,"title":"Lower"})");
        server->methodResponses["POST " + path("/workouts")] = saved;
        click(find("logSave"));
        QTRY_VERIFY(findVisible("resultCard"));
        QCOMPARE(qRound(find("resultCard")->width()), 620 - 2 * 32);
        QCOMPARE(find("resultTitle")->property("font").value<QFont>().pixelSize(), 40);
        QTRY_COMPARE(find("resultCrownIcon")->opacity(), 1.0);
        QQuickItem *line = findVisible("resultCrown");
        QVERIFY(line);
        QCOMPARE(line->property("text").toString(), QStringLiteral("New crown: Barbell Curl 140 lb × 8"));
        QCOMPARE(line->property("picture").toString(), pictureOne);
        QVERIFY(findIn(line, "resultLinePicture"));
        QCOMPARE(find("resultNextUp")->property("text").toString(), QStringLiteral("Lower"));
        QTRY_COMPARE(countVisible("resultNextUpPicture"), 1);
        click(find("resultDone"));
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("today-page"));
    }

    void aTallResultCardKeepsDoneInsideTheWindow()
    {
        // Many crowns at the smallest window: the lines scroll, Next up and Done stay in reach.
        startLogging();
        QByteArray crowns = "[";
        for (int i = 0; i < 6; ++i) {
            if (i)
                crowns += ",";
            crowns += R"({"exerciseId":1,"kind":"heaviest","workoutId":70,"performedOn":"2026-11-17","weight":)"
                      + QByteArray::number(140 + i) + R"(,"weightUnit":"lb","reps":8,"seconds":null,"distance":null,
                      "distanceUnit":null,"estimate":null,"estimateUnit":null})";
        }
        crowns += "]";
        server->methodResponses["POST " + path("/workouts")] = savedJson(crowns.constData());
        window()->resize(1100, 700);
        settle();
        click(find("logSave"));
        QTRY_VERIFY(findVisible("resultCard"));
        QTRY_COMPARE(countVisible("resultCrown"), 6);
        QQuickItem *done = findVisible("resultDone");
        QVERIFY(done);
        QTRY_VERIFY(done->mapToScene(QPointF(done->width(), done->height())).y() <= window()->height());
        QVERIFY(done->mapToScene(QPointF(0, 0)).y() >= 0);
        click(done);
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("today-page"));
    }

    // ---- Progress ----

    static QByteArray recordsJson()
    {
        return R"({"status":"ok","data":[{"exerciseId":1,"measure":"weight_reps","lastOn":"2026-11-16","records":[
 {"kind":"heaviest","workoutId":70,"performedOn":"2026-11-16","weight":140,"weightUnit":"lb","reps":8,"seconds":null,
  "distance":null,"distanceUnit":null,"estimate":null,"estimateUnit":null},
 {"kind":"e1rm","workoutId":70,"performedOn":"2026-11-16","weight":140,"weightUnit":"lb","reps":8,"seconds":null,
  "distance":null,"distanceUnit":null,"estimate":177.3,"estimateUnit":"lb"}]}]})";
    }

    static QByteArray seriesJson()
    {
        return R"({"status":"ok","data":{"exerciseId":1,"measure":"weight_reps","units":"lb","points":[
 {"workoutId":69,"performedOn":"2026-11-12","value":135,"best":null,"estimate":189,"volume":4860,"crowns":[]},
 {"workoutId":70,"performedOn":"2026-11-16","value":140,"best":null,"estimate":177.3,"volume":3360,"crowns":["heaviest"]}],
 "records":[{"kind":"heaviest","workoutId":70,"performedOn":"2026-11-16","weight":140,"weightUnit":"lb","reps":8,
  "seconds":null,"distance":null,"distanceUnit":null,"estimate":null,"estimateUnit":null},
 {"kind":"e1rm","workoutId":69,"performedOn":"2026-11-12","weight":135,"weightUnit":"lb","reps":12,"seconds":null,
  "distance":null,"distanceUnit":null,"estimate":189,"estimateUnit":"lb"}],
 "recent":[{"workoutId":70,"performedOn":"2026-11-16","sets":[{"warmup":false,"weight":140,"weightUnit":"lb","reps":8,
  "seconds":null,"distance":null,"distanceUnit":null}]}]}})";
    }

    static QByteArray historyJson()
    {
        return R"({"status":"ok","data":[
 {"id":70,"performedOn":"2026-11-16","routineId":51,"title":"Lower","note":null,"exerciseCount":4,"setCount":12,"updatedAt":"2026-11-16T18:00:00Z"},
 {"id":69,"performedOn":"2026-11-12","routineId":null,"title":null,"note":null,"exerciseCount":1,"setCount":3,"updatedAt":"2026-11-12T18:00:00Z"}]})";
    }

    void startOnProgress()
    {
        server->responses[path("/records")] = recordsJson();
        server->responses[path("/progress/1")] = seriesJson();
        server->responses[path("/workouts")] = historyJson();
        startOnToday();
        click(find("railProgress"));
        QTRY_VERIFY(findVisible("progressPage"));
        QTRY_COMPARE(countVisible("progressExercise"), 1);
    }

    void progressChartsTheFirstLoggedExerciseWithItsCrowns()
    {
        startOnProgress();
        QTRY_COMPARE(progress->seriesId(), 1);
        QTRY_COMPARE(find("progressName")->property("text").toString(), QStringLiteral("Barbell Curl"));
        QTRY_COMPARE(countVisible("chartPoint"), 1);
        QCOMPARE(countVisible("chartCrown"), 1);
        QCOMPARE(find("chartHigh")->property("text").toString(), QStringLiteral("140 lb"));
        QCOMPARE(find("progressChart")->property("crowned").toList(), QVariantList({false, true}));
        QCOMPARE(countVisible("progressRecord"), 2);
        QCOMPARE(find("progressRecord")->property("text").toString(), QStringLiteral("Heaviest: 140 lb × 8"));
        QVERIFY(findVisible("progressView-best") && findVisible("progressView-estimate") && findVisible("progressView-volume"));
    }

    void anotherViewRedrawsTheChart()
    {
        startOnProgress();
        QTRY_COMPARE(countVisible("chartPoint"), 1);
        click(find("progressView-volume"));
        QTRY_COMPARE(find("progressChart")->property("values").toList(), QVariantList({4860.0, 3360.0}));
        QCOMPARE(find("chartHigh")->property("text").toString(), QStringLiteral("4860 lb"));
    }

    void workoutsPerWeekShowTwelveWeeks()
    {
        startOnProgress();
        QTRY_COMPARE(countVisible("weekBar"), 12);
        int total = 0;
        QList<QQuickItem *> pending{window()->contentItem()};
        while (!pending.isEmpty()) {
            QQuickItem *item = pending.takeFirst();
            if (item->objectName() == QLatin1String("weekBar"))
                total += item->property("count").toInt();
            pending += item->childItems();
        }
        QCOMPARE(total, 2);
    }

    void theHistoryIsNewestFirstAndOpensAWorkout()
    {
        server->responses[path("/workouts/70")] = pastJson();
        startOnProgress();
        QTRY_COMPARE(countVisible("historyRow"), 2);
        QCOMPARE(find("historyRow")->property("text").toString(), QStringLiteral("Mon 16 Nov · Lower · 12 sets · 4 exercises"));
        click(find("historyRow"));
        QTRY_COMPARE(workouts->editingId(), 70);
        QTRY_VERIFY(findVisible("logPage"));
        QTRY_COMPARE(find("logTitle")->property("text").toString(), QStringLiteral("Edit a workout"));
    }

    void aSeriesThatCannotLoadSaysSoAndOffersTryAgain()
    {
        server->statuses[path("/progress/1")] = 500;
        server->responses[path("/records")] = recordsJson();
        server->responses[path("/workouts")] = historyJson();
        startOnToday();
        click(find("railProgress"));
        QTRY_VERIFY(findVisible("progressSeriesUnavailable"));
        server->statuses.remove(path("/progress/1"));
        server->responses[path("/progress/1")] = seriesJson();
        click(find("progressSeriesRetry"));
        QTRY_COMPARE(countVisible("chartPoint"), 1);
    }

    void withWorkoutsLoggedAndNoProgramProgressStillOffersToLog()
    {
        startOnProgress();
        QVERIFY(!findVisible("progressEmpty"));
        QVERIFY(findVisible("progressLogAny"));
        click(find("progressLogAny"));
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("log-page"));
        QCOMPARE(workouts->routineId(), 0);
    }

    void nothingLoggedYetSaysSoAndOffersToLog()
    {
        server->responses[path("/today")] = todayJson(curlItem());
        startOnToday();
        click(find("railProgress"));
        QTRY_VERIFY(findVisible("progressEmpty"));
        QCOMPARE(find("progressEmpty")->property("text").toString(),
                 QStringLiteral("Nothing logged yet. Your first workout starts the story. Every exercise you log gets "
                                "its chart and records here, with your workouts week by week."));
        click(findIn(find("progressEmpty"), "emptyStateAction"));
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("log-page"));
        QCOMPARE(workouts->routineId(), 51);
    }

    void progressThatCannotLoadOffersTryAgain()
    {
        server->statuses[path("/records")] = 500;
        startOnToday();
        click(find("railProgress"));
        QTRY_VERIFY(findVisible("progressUnavailable"));
        server->statuses.remove(path("/records"));
        server->responses[path("/records")] = recordsJson();
        server->responses[path("/progress/1")] = seriesJson();
        click(find("progressRetry"));
        QTRY_COMPARE(countVisible("progressExercise"), 1);
    }

    // ---- Progress: the facelift (spec §3) ----

    void progressAtTheNarrowestWindowKeepsTheMainAreaWide()
    {
        // Review focus 2: at 1100px the 320px list leaves the main area at least 480px, and nothing goes past the edge.
        startOnProgress();
        window()->resize(1100, 700);
        QQuickItem *list = findVisible("progressList");
        QQuickItem *main = findVisible("progressMain");
        QVERIFY(list && main);
        QTRY_COMPARE(qRound(list->width()), 320);
        QTRY_VERIFY(main->width() >= 480);
        settle();
        QVERIFY(main->mapToScene(QPointF(main->width(), 0)).x() <= window()->width());
        QQuickItem *chart = find("progressChart");
        QVERIFY(chart->mapToScene(QPointF(chart->width(), 0)).x() <= window()->width());
    }

    void theProgressListShowsPicturesAndMarksTheChosenRow()
    {
        startOnProgress();
        QTRY_COMPARE(progress->seriesId(), 1);
        QQuickItem *row = findVisible("progressExercise");
        QQuickItem *picture = findIn(row, "progressPicture");
        QVERIFY(picture);
        QCOMPARE(qRound(picture->width()), 60);
        QCOMPARE(qRound(picture->height()), 40);
        QCOMPARE(findIn(row, "progressExerciseName")->property("text").toString(), QStringLiteral("Barbell Curl"));
        QCOMPARE(row->property("color").value<QColor>(), preferences->accentSubtle);
        window()->resize(2560, 1440);
        QTRY_COMPARE(qRound(picture->width()), 78);           // 60 * 1.3
        QTRY_COMPARE(qRound(findVisible("progressList")->width()), 416);
    }

    void theChartHasAValueAxisAndDatesAlongItsFoot()
    {
        startOnProgress();
        QTRY_COMPARE(countVisible("chartPoint"), 1);
        QCOMPARE(countVisible("chartTick"), 4);                // 134, 136, 138, 140 lb
        QCOMPARE(find("chartTick")->property("text").toString(), QStringLiteral("134 lb"));
        QCOMPARE(countVisible("chartDate"), 2);
        QCOMPARE(find("chartDate")->property("text").toString(), QStringLiteral("Thu 12 Nov"));
        QCOMPARE(find("chartHigh")->property("text").toString(), QStringLiteral("140 lb"));
        click(find("progressView-volume"));
        QTRY_COMPARE(countVisible("chartTick"), 5);            // 3000 to 5000 lb
        QCOMPARE(find("chartHigh")->property("text").toString(), QStringLiteral("4860 lb"));
    }

    void eachWeeksBarSaysItsCountAndTheNewestWeekIsNamed()
    {
        startOnProgress();
        QTRY_COMPARE(countVisible("weekCount"), 12);
        QList<QQuickItem *> bars;
        QList<QQuickItem *> pending{window()->contentItem()};
        while (!pending.isEmpty()) {
            QQuickItem *item = pending.takeFirst();
            if (item->objectName() == QLatin1String("weekBar"))
                bars << item;
            pending += item->childItems();
        }
        QCOMPARE(bars.size(), 12);
        QQuickItem *newest = bars.last();                      // oldest first, as the model is
        QCOMPARE(newest->property("count").toInt(), 1);
        QCOMPARE(newest->property("label").toString(), QStringLiteral("16 Nov"));
        QVERIFY(newest->property("labelled").toBool());
        QCOMPARE(findIn(newest, "weekCount")->property("text").toString(), QStringLiteral("1"));
        QVERIFY(findIn(newest, "weekLabel")->isVisible());
    }

    void theHistorySitsBesideWorkoutsPerWeek()
    {
        startOnProgress();
        QTRY_VERIFY(findVisible("perWeekCard") && findVisible("historyCard"));
        settle();
        QQuickItem *week = find("perWeekCard");
        QQuickItem *history = find("historyCard");
        QCOMPARE(qRound(history->mapToScene(QPointF(0, 0)).y()), qRound(week->mapToScene(QPointF(0, 0)).y()));
        QVERIFY(history->mapToScene(QPointF(0, 0)).x() >= week->mapToScene(QPointF(week->width(), 0)).x());
        QCOMPARE(findIn(history, "historyDay")->property("text").toString(), QStringLiteral("Mon 16 Nov · Lower"));
        QCOMPARE(findIn(history, "historyCounts")->property("text").toString(), QStringLiteral("12 sets · 4 exercises"));
    }

    // ---- Programs ----

    void theListMarksTheActiveProgramAndOpensIt()
    {
        startOnPrograms();
        QCOMPARE(countVisible("programRow"), 2);
        QCOMPARE(countVisible("programRowActive"), 1);
        QCOMPARE(find("programTitleField")->property("text").toString(), QStringLiteral("Upper/Lower"));
        click(find("programMore"));
        QTRY_VERIFY(moreMenuIsOpen("programMore"));
        QVERIFY(moreItem("programMore", "programDelete"));
        QVERIFY(!moreItem("programMore", "programActivate"));
        QTest::keyClick(window(), Qt::Key_Escape);
        QTRY_VERIFY(!moreMenuIsOpen("programMore"));
    }

    void creatingAProgramOpensIt()
    {
        startOnPrograms();
        server->methodResponses["POST " + path("/programs")] = programJson(7);
        click(find("newProgramCard"));
        QTRY_VERIFY(findVisible("newProgramField"));
        click(find("newProgramField"));
        type("Summer");
        click(find("newProgramButton"));
        QTRY_COMPARE(lastBodyTo("POST", "/programs"), QJsonObject({{"title", "Summer"}}));
        QTRY_COMPARE(programs->currentId(), 7);
        QTRY_VERIFY(findVisible("newProgramCard"));
    }

    void aBlankNameIsCaughtBeforeSending()
    {
        startOnPrograms();
        click(find("newProgramCard"));
        QTRY_VERIFY(findVisible("newProgramButton"));
        click(find("newProgramButton"));
        QTRY_VERIFY(findVisible("programsError"));
        QVERIFY(requestsTo("POST", "/programs").isEmpty());
    }

    void renamingOnEnter()
    {
        startOnPrograms();
        server->methodResponses["PUT " + path("/programs/5")] = programJson();
        click(find("programTitleField"));
        QTest::keyClick(window(), Qt::Key_A, Qt::ControlModifier);
        type("UL");
        QTest::keyClick(window(), Qt::Key_Return);
        QTRY_COMPARE(lastBodyTo("PUT", "/programs/5"), QJsonObject({{"title", "UL"}}));
    }

    void theTitleFieldStillFollowsTheOpenProgramAfterARefusedRename()
    {
        startOnPrograms();
        QByteArray mine = programJson(6);
        mine.replace("Upper/Lower", "Mine");
        mine.replace(R"("active":true)", R"("active":false)");
        server->responses[path("/programs/6")] = mine;
        click(find("programTitleField"));
        QTest::keyClick(window(), Qt::Key_A, Qt::ControlModifier);
        QTest::keyClick(window(), Qt::Key_Space);
        QTest::keyClick(window(), Qt::Key_Return);
        QTRY_VERIFY(findVisible("programsError"));
        programs->open(6);
        QTRY_COMPARE(find("programTitleField")->property("text").toString(), QStringLiteral("Mine"));
    }

    void aDayChipSendsTheWholeSet()
    {
        startOnPrograms();
        server->methodResponses["PUT " + path("/programs/5/days")] = programJson();
        click(find("day-2"));
        QTRY_COMPARE(lastBodyTo("PUT", "/programs/5/days").value("days").toArray(), QJsonArray({0, 1, 2, 3, 4}));
    }

    void theListStillNamesTheDays()
    {
        startOnPrograms();
        const QList<QQuickItem *> rows = visibleItems("programRow");
        QCOMPARE(rows.size(), 2);
        QVERIFY(findIn(rows[0], "programRowSubtitle", true));
        QCOMPARE(findIn(rows[0], "programRowSubtitle", true)->property("text").toString(),
                 QStringLiteral("2 routines · Mon, Tue, Thu, Fri"));
    }

    void inRotationIsChosenAndTheChipsShowThePlannedDays()
    {
        startOnPrograms();
        QVERIFY(find("schedule-rotation")->property("chosen").toBool());
        QVERIFY(find("day-0")->property("chosen").toBool());
        QVERIFY(!find("day-2")->property("chosen").toBool());
        QVERIFY(!findVisible("daySlot-0"));
        QCOMPARE(find("routinesHeading")->property("text").toString(), QStringLiteral("Routines, in rotation"));
    }

    void onSetDaysSwitchesWithoutSendingDays()
    {
        startOnPrograms();
        server->methodResponses["PUT " + path("/programs/5/schedule")] = daysProgramJson();
        click(find("schedule-days"));
        QTRY_COMPARE(requestsTo("PUT", "/programs/5/schedule").size(), 1);
        const QJsonObject sent = lastBodyTo("PUT", "/programs/5/schedule");
        QCOMPARE(sent.value("schedule").toString(), QStringLiteral("days"));
        QVERIFY(!sent.contains("days"));
        QTRY_VERIFY(findVisible("daySlot-0"));
        QVERIFY(!findVisible("day-0"));
    }

    void eachDaySlotNamesItsRoutineOrRest()
    {
        startOnPrograms(daysProgramJson());
        QTRY_VERIFY(findVisible("daySlot-0"));
        QVERIFY(find("schedule-days")->property("chosen").toBool());
        QCOMPARE(findIn(find("daySlot-0"), "daySlotText")->property("text").toString(), QStringLiteral("Upper"));
        QCOMPARE(findIn(find("daySlot-1"), "daySlotText")->property("text").toString(), QStringLiteral("Lower"));
        QCOMPARE(findIn(find("daySlot-2"), "daySlotText")->property("text").toString(), QStringLiteral("Rest"));
        QCOMPARE(find("routinesHeading")->property("text").toString(), QStringLiteral("Routines, by day"));
        QCOMPARE(find("daysHint")->property("text").toString(),
                 QStringLiteral("Each day shows its own routine; the days between are for resting."));
    }

    void pickingARoutineForADaySendsTheWholeWeek()
    {
        startOnPrograms(daysProgramJson());
        server->methodResponses["PUT " + path("/programs/5/schedule")] = daysProgramJson();
        QTRY_VERIFY(findVisible("daySlot-2"));
        click(find("daySlot-2"));
        QTRY_VERIFY(findVisible("daySlotOption-50"));
        click(find("daySlotOption-50"));
        QTRY_COMPARE(requestsTo("PUT", "/programs/5/schedule").size(), 1);
        const QJsonObject sent = lastBodyTo("PUT", "/programs/5/schedule");
        QCOMPARE(sent.value("schedule").toString(), QStringLiteral("days"));
        QCOMPARE(sent.value("days").toArray(), QJsonArray({
            QJsonObject({{"weekday", 0}, {"routineId", 50}}), QJsonObject({{"weekday", 1}, {"routineId", 51}}),
            QJsonObject({{"weekday", 2}, {"routineId", 50}}), QJsonObject({{"weekday", 3}, {"routineId", 50}}),
            QJsonObject({{"weekday", 4}, {"routineId", 51}})}));
    }

    void restTakesADaysRoutineAway()
    {
        startOnPrograms(daysProgramJson());
        server->methodResponses["PUT " + path("/programs/5/schedule")] = daysProgramJson();
        QTRY_VERIFY(findVisible("daySlot-4"));
        click(find("daySlot-4"));
        QTRY_VERIFY(findVisible("daySlotOption-rest"));
        click(find("daySlotOption-rest"));
        QTRY_COMPARE(requestsTo("PUT", "/programs/5/schedule").size(), 1);
        const QJsonArray days = lastBodyTo("PUT", "/programs/5/schedule").value("days").toArray();
        QCOMPARE(days.size(), 3);
        for (const QJsonValue &day : days)
            QVERIFY(day.toObject().value("weekday").toInt() != 4);
    }

    void routineCardsShowTheirDaysOnSetDays()
    {
        startOnPrograms(daysProgramJson());
        settle();
        const QList<QQuickItem *> cards = visibleItems("routineRow");
        QCOMPARE(cards.size(), 2);
        QCOMPARE(findIn(cards[0], "routineDays", true)->property("text").toString(), QStringLiteral("Mon · Thu"));
        QCOMPARE(findIn(cards[1], "routineDays", true)->property("text").toString(), QStringLiteral("Tue · Fri"));
        QVERIFY(!findIn(cards[0], "routineNextUp", true) && !findIn(cards[1], "routineNextUp", true));
    }

    void theHeadingLineSaysTodaysRoutineOnSetDays()
    {
        // Tuesday 17 November: Lower's day.
        server->responses[path("/today")] = R"({"status":"ok","data":{"program":{"id":5,"title":"Upper/Lower"},
 "schedule":"days","restDay":false,"today":{"routineId":51,"title":"Lower"},
 "nextUp":{"routineId":51,"title":"Lower","items":[]},"plannedDay":"2026-11-17","crowns":[],"week":[]}})";
        startOnPrograms(daysProgramJson());
        QTRY_COMPARE(find("programSummary")->property("text").toString(),
                     QStringLiteral("2 routines, on set days · Today: Lower"));
    }

    void onARestDayTheHeadingNamesTheNextDaysRoutine()
    {
        server->responses[path("/today")] = R"({"status":"ok","data":{"program":{"id":5,"title":"Upper/Lower"},
 "schedule":"days","restDay":true,"today":null,
 "nextUp":{"routineId":50,"title":"Upper","items":[]},"plannedDay":"2026-11-19","crowns":[],"week":[]}})";
        startOnPrograms(daysProgramJson());
        QTRY_COMPARE(find("programSummary")->property("text").toString(),
                     QStringLiteral("2 routines, on set days · Thursday: Upper"));
    }

    void openingAnotherProgramClosesTheNamingCard()
    {
        startOnPrograms();
        server->methodResponses["POST " + path("/routines")] = programJson();
        click(find("newRoutineCard"));
        QTRY_VERIFY(findVisible("newRoutineField"));
        click(find("newRoutineField"));
        type("Arms");
        QCOMPARE(find("newRoutineField")->property("text").toString(), QStringLiteral("Arms"));
        QByteArray mine = programJson(6);
        mine.replace("Upper/Lower", "Mine");
        server->responses[path("/programs/6")] = mine;
        programs->open(6);
        QTRY_COMPARE(programs->currentId(), 6);
        QTRY_VERIFY(!findVisible("newRoutineField"));
        QCOMPARE(find("newRoutineField")->property("text").toString(), QString());
        QVERIFY(requestsTo("POST", "/routines").isEmpty());
    }

    void addingARoutine()
    {
        startOnPrograms();
        server->methodResponses["POST " + path("/routines")] = programJson();
        click(find("newRoutineCard"));
        QTRY_VERIFY(findVisible("newRoutineField"));
        click(find("newRoutineField"));
        type("Arms");
        click(find("newRoutineButton"));
        QTRY_COMPARE(lastBodyTo("POST", "/routines"), QJsonObject({{"programId", 5}, {"title", "Arms"}}));
    }

    void deletingAProgramAsksFirst()
    {
        startOnPrograms();
        server->methodResponses["DELETE " + path("/programs/5")] = R"({"status":"ok","data":[]})";
        click(find("programMore"));
        QTRY_VERIFY(moreItem("programMore", "programDelete"));
        pick(moreItem("programMore", "programDelete"));
        QTRY_VERIFY(findVisible("confirmDialog"));
        click(find("confirmNo"));
        QTRY_VERIFY(!findVisible("confirmDialog"));
        QVERIFY(requestsTo("DELETE", "/programs/5").isEmpty());
        click(find("programMore"));
        QTRY_VERIFY(moreItem("programMore", "programDelete"));
        pick(moreItem("programMore", "programDelete"));
        QTRY_VERIFY(findVisible("confirmYes"));
        click(find("confirmYes"));
        QTRY_COMPARE(requestsTo("DELETE", "/programs/5").size(), 1);
        QTRY_COMPARE(programs->currentId(), 0);
    }

    void followingAndDuplicatingAnotherProgram()
    {
        startOnPrograms();
        QByteArray mine = programJson(6);
        mine.replace(R"("active":true)", R"("active":false)");
        server->responses[path("/programs/6")] = mine;
        server->methodResponses["POST " + path("/programs/6/activate")] = twoPrograms();
        server->methodResponses["POST " + path("/programs/6/duplicate")] = programJson(8);
        programs->open(6);
        QTRY_COMPARE(programs->currentId(), 6);
        click(find("programMore"));
        QTRY_VERIFY(moreItem("programMore", "programActivate"));
        pick(moreItem("programMore", "programActivate"));
        QTRY_COMPARE(requestsTo("POST", "/programs/6/activate").size(), 1);
        click(find("programDuplicate"));
        QTRY_COMPARE(requestsTo("POST", "/programs/6/duplicate").size(), 1);
    }

    void altDownMovesARoutine()
    {
        startOnPrograms();
        server->methodResponses["POST " + path("/routines/reorder")] = programJson();
        click(find("routineGrip"));
        QVERIFY(requestsTo("POST", "/routines/reorder").isEmpty());
        QTest::keyClick(window(), Qt::Key_Down, Qt::AltModifier);
        QTRY_COMPARE(lastBodyTo("POST", "/routines/reorder"),
                     QJsonObject({{"programId", 5}, {"order", QJsonArray{51, 50}}}));
    }

    void draggingTheGripMovesARoutine()
    {
        startOnPrograms();
        server->methodResponses["POST " + path("/routines/reorder")] = programJson();
        settle();
        settle();
        QQuickItem *grip = find("routineGrip");
        QVERIFY(grip);
        QQuickItem *card = find("routineRow");
        const QPoint from = grip->mapToScene(QPointF(grip->width() / 2, grip->height() / 2)).toPoint();
        const QPoint to = from + QPoint(int(card->width() * 0.8), 0);
        QTest::mousePress(window(), Qt::LeftButton, Qt::NoModifier, from);
        for (int step = 1; step <= 10; ++step)
            QTest::mouseMove(window(), from + (to - from) * step / 10, 20);
        QTest::mouseRelease(window(), Qt::LeftButton, Qt::NoModifier, to);
        QTRY_COMPARE(lastBodyTo("POST", "/routines/reorder").value("order").toArray(), QJsonArray({51, 50}));
    }

    void editOpensTheRoutineEditor()
    {
        startOnPrograms();
        click(find("routineEdit"));
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("routine-page"));
        QCOMPARE(programs->currentRoutineId(), 50);
    }

    void aProgramGoneElsewhereClosesAndSaysSo()
    {
        startOnPrograms();
        server->methodStatuses["PUT " + path("/programs/5")] = 404;
        server->methodResponses["PUT " + path("/programs/5")] = R"({"status":"error","message":"not found"})";
        server->statuses[path("/programs/5")] = 404;      // the re-fetch confirms the program is gone
        click(find("programTitleField"));
        QTest::keyClick(window(), Qt::Key_A, Qt::ControlModifier);
        type("UL");
        QTest::keyClick(window(), Qt::Key_Return);
        QTRY_VERIFY(findVisible("programsNotice"));
        QVERIFY(!findVisible("programTitleField"));
    }

    void programsFitsTheNarrowestWindow()
    {
        startOnPrograms();
        window()->resize(1100, 700);
        settle();
        QQuickItem *list = find("programsList");
        QQuickItem *detail = find("programsDetail");
        QVERIFY(list && detail);
        QTRY_COMPARE(list->width(), qreal(300));
        QVERIFY(detail->width() >= 480);
        QVERIFY(detail->mapToScene(QPointF(0, 0)).x() >= list->mapToScene(QPointF(list->width(), 0)).x());
        const qreal detailRight = detail->mapToScene(QPointF(detail->width(), 0)).x();
        QVERIFY(detailRight <= window()->width());
        QVERIFY(detail->property("contentWidth").toReal() <= detail->width());
        for (QQuickItem *card : visibleItems("routineRow"))
            QVERIFY(card->mapToScene(QPointF(card->width(), 0)).x() <= detailRight + 0.5);
        // A long routine name wraps to two lines at most, inside its card.
        QByteArray program = programJson();
        program.replace(R"("title":"Upper")", R"("title":"Upper body, heavy pressing and pulling with a long name")");
        server->responses[path("/programs/5")] = program;
        programs->open(5);
        QTRY_COMPARE(find("routineTitle")->property("text").toString(),
                     QStringLiteral("Upper body, heavy pressing and pulling with a long name"));
        settle();
        QQuickItem *title = find("routineTitle");
        QQuickItem *card = visibleItems("routineRow").first();
        QVERIFY(title->property("lineCount").toInt() <= 2);
        const QRectF cardBox(card->mapToScene(QPointF(0, 0)), card->size());
        QVERIFY(cardBox.contains(QRectF(title->mapToScene(QPointF(0, 0)), title->size())));
    }

    void theRoutineCardsShowTheirPicturesCountsAndNextUp()
    {
        // Lower holds Kettlebell Halo (id 5, no pictures); Today says Lower is next up in program 5.
        QByteArray program = programJson();
        program.replace(R"({"id":51,"title":"Lower","items":[]})",
                        R"({"id":51,"title":"Lower","items":[{"id":501,"exerciseId":5,"sets":4,"repsMin":8,"repsMax":12,"targetWeight":null,"targetUnit":null,"targetSeconds":null,"targetDistance":null,"distanceUnit":null,"restSeconds":null,"note":null}]})");
        server->responses[path("/today")] = todayJson(curlItem());
        startOnPrograms(program);
        QTRY_COMPARE(find("programSummary")->property("text").toString(),
                     QStringLiteral("2 routines, in rotation · Next up: Lower"));
        settle();
        const QList<QQuickItem *> cards = visibleItems("routineRow");
        QCOMPARE(cards.size(), 2);
        QCOMPARE(findIn(cards[0], "routineSummary")->property("text").toString(), QStringLiteral("1 exercise · 3 sets"));
        QCOMPARE(findIn(cards[1], "routineSummary")->property("text").toString(), QStringLiteral("1 exercise · 4 sets"));
        QVERIFY(!findIn(cards[0], "routineNextUp", true));
        QVERIFY(findIn(cards[1], "routineNextUp", true));
        QCOMPARE(qvariant_cast<QObject *>(cards[1]->property("border"))->property("color").value<QColor>(),
                 preferences->property("accentColor").value<QColor>());
        // The mosaic: six cells a card, the first holding the routine's first picture.
        QCOMPARE(countVisible("routineMosaicCell"), 12);
        QTRY_COMPARE(findIn(cards[0], "routineMosaicPicture", true)->property("name").toString(), pictureOne);
        // An exercise with no pictures shows the placeholder, filling its cell.
        QQuickItem *halo = findIn(cards[1], "routineMosaicPicture", true);
        QVERIFY(halo);
        QVERIFY(halo->width() > 0);
        QCOMPARE(halo->width(), halo->parentItem()->width());
        QCOMPARE(halo->height(), halo->parentItem()->height());
        QVERIFY(findIn(halo, "picturePlaceholder", true));
        // Deleting a routine lives in its editor now.
        QVERIFY(!find("routineDelete"));
    }

    void theRoutinesGoTwoAcrossOnALaptopAndThreeOnAWideWindow()
    {
        startOnPrograms();
        window()->resize(1280, 800);
        settle();
        const QList<QQuickItem *> cards = visibleItems("routineRow");
        QQuickItem *add = find("routineAddCell");
        QVERIFY(add);
        QTRY_COMPARE(cards[1]->y(), cards[0]->y());
        QVERIFY(cards[1]->x() > cards[0]->x());
        QTRY_VERIFY(add->y() > cards[0]->y());              // two across: "+ Add routine" starts a second row
        QCOMPARE(find("day-0")->width(), qreal(52));        // the larger day chips
        window()->resize(2560, 1440);
        QTRY_COMPARE(add->y(), cards[0]->y());              // three across
        QTRY_COMPARE(find("day-0")->width(), qreal(68));    // 52 x 1.3 = 67.6
    }

    void newProgramAsksForTheNameOnlyAfterItIsClicked()
    {
        startOnPrograms();
        QVERIFY(findVisible("newProgramCard"));
        QVERIFY(!findVisible("newProgramField"));
        click(find("newProgramCard"));
        QTRY_VERIFY(findVisible("newProgramField"));
        QVERIFY(find("newProgramField")->hasActiveFocus());
        QTest::keyClick(window(), Qt::Key_Escape);
        QTRY_VERIFY(findVisible("newProgramCard"));
        QVERIFY(!findVisible("newProgramField"));
        QVERIFY(requestsTo("POST", "/programs").isEmpty());
    }

    void thePencilRenamesInPlace()
    {
        startOnPrograms();
        server->methodResponses["PUT " + path("/programs/5")] = programJson();
        click(find("programRename"));
        QTRY_VERIFY(find("programTitleField")->hasActiveFocus());
        type("UL");                                         // the pencil selects the title, so typing replaces it
        QTest::keyClick(window(), Qt::Key_Return);
        QTRY_COMPARE(lastBodyTo("PUT", "/programs/5"), QJsonObject({{"title", "UL"}}));
    }

    // ---- The shell and Settings ----

    void theRailHasTheFourPlacesAtTheTopAndSettingsBySignOut()
    {
        startSignedIn();
        settle();
        const QStringList top = {"railToday", "railPrograms", "railCatalog", "railProgress"};
        qreal last = -1;
        for (const QString &name : top) {
            QQuickItem *button = findVisible(name.toUtf8().constData());
            QVERIFY2(button, qPrintable(name));
            const qreal y = button->mapToScene(QPointF(0, 0)).y();
            QVERIFY2(y > last, qPrintable(name));
            last = y;
            QVERIFY2(!button->property("label").toString().isEmpty(), qPrintable(name));
        }
        QQuickItem *settings = findVisible("railSettings");
        QQuickItem *signOut = findVisible("railSignOut");
        QVERIFY(settings && signOut);
        // Settings sits at the foot with Sign out, well below the four places.
        const qreal settingsY = settings->mapToScene(QPointF(0, 0)).y();
        QVERIFY(settingsY > window()->height() / 2);
        QVERIFY(signOut->mapToScene(QPointF(0, 0)).y() > settingsY);
        // Each button shows its label under its icon.
        QVERIFY(findVisible("railLabel"));
        click(settings);
        QTRY_VERIFY(findVisible("settingsPage"));
    }

    void thereIsNoTopBarAndCtrlKDoesNothing()
    {
        startSignedIn();
        settle();
        QVERIFY(!find("topBar"));
        QVERIFY(!find("quickSearchField"));
        QTest::keyClick(window(), Qt::Key_K, Qt::ControlModifier);
        settle();
        QVERIFY(!find("quickSearchResults"));
    }

    void theSizeStepFollowsTheWindow()
    {
        startSignedIn();
        click(find("railCatalog"));
        QTRY_VERIFY(findVisible("catalogTitle"));
        QQuickItem *title = find("catalogTitle");
        const int base = title->property("font").value<QFont>().pixelSize();
        window()->resize(2560, 1440);
        QTRY_COMPARE(title->property("font").value<QFont>().pixelSize(), qRound(base * 1.3));
        window()->resize(1600, 1000);
        QTRY_COMPARE(title->property("font").value<QFont>().pixelSize(), base);
    }

    void settingsShowsTheProfileAndSavesAPickAtOnce()
    {
        startSignedIn();
        nav->navigateTo("settings-page");
        QTRY_VERIFY(findVisible("settingsPage"));
        QTRY_COMPARE(find("units-lb")->property("chosen").toBool(), true);
        server->methodResponses["PUT " + path("/profile")] = profileJson("done");
        click(find("units-kg"));
        QTRY_COMPARE(requestsTo("PUT", "/profile").size(), 1);
        QCOMPARE(lastBodyTo("PUT", "/profile"), QJsonObject({{"units", "kg"}}));
    }

    void anIncrementIsCheckedBeforeItIsSaved()
    {
        startSignedIn();
        nav->navigateTo("settings-page");
        QTRY_VERIFY(findVisible("upperIncrementField"));
        click(find("upperIncrementField"));
        QTest::keyClick(window(), Qt::Key_A, Qt::ControlModifier);
        type("0.3");
        QTest::keyClick(window(), Qt::Key_Return);
        QTRY_VERIFY(findVisible("settingsError"));
        QCOMPARE(find("settingsError")->property("text").toString(), QStringLiteral("An increment is 0.25 to 100, in steps of 0.25"));
        QVERIFY(requestsTo("PUT", "/profile").isEmpty());
    }

    void anEquipmentChipSendsTheWholeList()
    {
        startSignedIn();
        nav->navigateTo("settings-page");
        QTRY_VERIFY(findVisible("equipment-dumbbell"));
        click(find("equipment-dumbbell"));
        QTRY_COMPARE(requestsTo("PUT", "/profile").size(), 1);
        QCOMPARE(lastBodyTo("PUT", "/profile").value("equipment").toArray(),
                 QJsonArray({"barbell", "dumbbell", "bodyweight"}));
    }

    void aRefusedSettingSaysWhyAndKeepsTheRest()
    {
        startSignedIn();
        nav->navigateTo("settings-page");
        QTRY_VERIFY(findVisible("goal-muscle"));
        server->methodStatuses["PUT " + path("/profile")] = 503;
        server->methodResponses["PUT " + path("/profile")] = R"({"status":"error","message":"down"})";
        click(find("goal-muscle"));
        QTRY_VERIFY(findVisible("settingsError"));
        QCOMPARE(find("goal-general")->property("chosen").toBool(), true);   // the profile is unchanged
    }

    void devicesAreListedAndAnotherCanBeSignedOut()
    {
        server->responses[path("/devices")] = R"({"status":"ok","data":[
 {"id":"f00dfeedf00dfeed","label":"f00dfeed","current":true,"lastSignIn":"2026-11-05T08:00:00Z"},
 {"id":"0a1b2c3d4e5f6071","label":"0a1b2c3d","current":false,"lastSignIn":null}]})";
        startSignedIn();
        nav->navigateTo("settings-page");
        QTRY_COMPARE(countVisible("deviceRow"), 2);
        QCOMPARE(countVisible("removeDevice"), 1);                 // never on this device's own row
        click(find("removeDevice"));
        QTRY_COMPARE(requestsTo("DELETE", "/devices/0a1b2c3d4e5f6071").size(), 1);
    }

    void resetTheLookRestoresTheTokens()
    {
        startSignedIn();
        preferences->setProperty("accentColor", QColor("#123456"));
        nav->navigateTo("settings-page");
        QTRY_VERIFY(findVisible("resetLook"));
        QTRY_VERIFY(profile->loaded());   // the Training section grows once it has, which moves what is below it
        click(find("resetLook"));
        QTRY_COMPARE(preferences->property("accentColor").value<QColor>(), QColor("#8E5CF5"));
    }

    void settingsCardsSitTwoAcrossOnTheLaptopAndThreeOnTheWideScreen()
    {
        startSignedIn();
        window()->resize(1280, 800);
        nav->navigateTo("settings-page");
        QTRY_VERIFY(findVisible("settingsTraining"));
        QTRY_VERIFY(profile->loaded());
        settle();
        const auto at = [](QQuickItem *item) { return item->mapToScene(QPointF(0, 0)); };
        QQuickItem *training = find("settingsTraining");
        QQuickItem *equipment = find("settingsEquipment");
        QQuickItem *account = find("settingsAccount");
        QQuickItem *look = find("settingsLook");
        QVERIFY(training && equipment && account && look);
        // Two across: Training and Look on the left, equipment and Account on the right.
        QCOMPARE(at(equipment).y(), at(training).y());
        QVERIFY(at(equipment).x() > at(training).x() + training->width());
        QCOMPARE(at(account).x(), at(equipment).x());
        QVERIFY(at(account).y() >= at(equipment).y() + equipment->height());
        QCOMPARE(at(look).x(), at(training).x());
        QVERIFY(at(look).y() >= at(training).y() + training->height());
        QVERIFY(at(equipment).x() + equipment->width() <= window()->width());
        // Three across on a wide window: Account joins the first row, Look sits under it.
        window()->resize(2560, 1440);
        QTRY_COMPARE(at(account).y(), at(training).y());
        QVERIFY(at(account).x() > at(equipment).x() + equipment->width());
        QCOMPARE(at(look).x(), at(account).x());
        QVERIFY(at(look).y() >= at(account).y() + account->height());
        QVERIFY(at(account).x() + account->width() <= window()->width());
        // And back to two when the window narrows again.
        window()->resize(1280, 800);
        QTRY_COMPARE(at(account).x(), at(equipment).x());
    }

    void settingsFitsTheNarrowestWindow()
    {
        startSignedIn();
        window()->resize(1100, 700);
        nav->navigateTo("settings-page");
        QTRY_VERIFY(profile->loaded());
        QTRY_VERIFY(findVisible("goal-general"));
        settle();
        for (const char *name : {"settingsTraining", "settingsEquipment", "settingsAccount", "settingsLook"}) {
            QQuickItem *card = find(name);
            QVERIFY2(card, name);
            QVERIFY2(card->mapToScene(QPointF(card->width(), 0)).x() <= window()->width(), name);
        }
        // Every control of the Training card stays inside it: nothing runs off its right edge.
        QQuickItem *training = find("settingsTraining");
        const qreal left = training->mapToScene(QPointF(0, 0)).x();
        const qreal right = training->mapToScene(QPointF(training->width(), 0)).x();
        for (const char *name : {"units-kg", "goal-general", "days-6", "weekStart-sun", "lowerIncrementField",
                                 "replayIntro"}) {
            QQuickItem *control = find(name);
            QVERIFY2(control, name);
            QVERIFY2(control->mapToScene(QPointF(0, 0)).x() >= left, name);
            QVERIFY2(control->mapToScene(QPointF(control->width(), 0)).x() <= right, name);
        }
    }

    void everyPieceOfEquipmentIsASwitchInTwoColumnsAndAllAreOn()
    {
        // The server gives every account all of it now (facelift spec §4); the page just shows the profile.
        server->responses[path("/profile")] = profileJson("done",
            R"(["barbell","dumbbell","kettlebell","machine","cable","bands","bodyweight","bench","pull-up bar","other"])");
        startSignedIn();
        nav->navigateTo("settings-page");
        QTRY_VERIFY(findVisible("equipment-barbell"));
        settle();
        for (const char *word : {"barbell", "dumbbell", "kettlebell", "machine", "cable", "bands", "bodyweight", "bench",
                                 "pull-up bar", "other"}) {
            QQuickItem *row = find(QStringLiteral("equipment-") + QLatin1String(word));
            QVERIFY2(row && row->isVisible(), word);
            QVERIFY2(row->property("chosen").toBool(), word);
        }
        QVERIFY(findVisible("equipmentAllOn"));
        QCOMPARE(find("equipmentAllOn")->property("text").toString(),
                 QStringLiteral("Everything is on until you turn off what you don't have."));
        // Two columns: barbell and dumbbell share a row; kettlebell starts the next one under barbell.
        const auto at = [this](const char *name) { return find(name)->mapToScene(QPointF(0, 0)); };
        QCOMPARE(at("equipment-dumbbell").y(), at("equipment-barbell").y());
        QVERIFY(at("equipment-dumbbell").x() > at("equipment-barbell").x());
        QCOMPARE(at("equipment-kettlebell").x(), at("equipment-barbell").x());
        QVERIFY(at("equipment-kettlebell").y() > at("equipment-barbell").y());
        // Turning one off sends the whole list without it, in the server's order.
        click(find("equipment-machine"));
        QTRY_COMPARE(requestsTo("PUT", "/profile").size(), 1);
        QCOMPARE(lastBodyTo("PUT", "/profile").value("equipment").toArray(),
                 QJsonArray({"barbell", "dumbbell", "kettlebell", "cable", "bands", "bodyweight", "bench",
                             "pull-up bar", "other"}));
    }

    void thisDeviceReadsThisDeviceWithItsShortIdBeneath()
    {
        server->responses[path("/devices")] = R"({"status":"ok","data":[
 {"id":"f00dfeedf00dfeed","label":"f00dfeed","current":true,"lastSignIn":"2026-11-05T08:00:00Z"},
 {"id":"0a1b2c3d4e5f6071","label":"0a1b2c3d","current":false,"lastSignIn":null}]})";
        startSignedIn();
        nav->navigateTo("settings-page");
        QTRY_COMPARE(countVisible("deviceRow"), 2);
        settle();
        QList<QQuickItem *> rows;
        QList<QQuickItem *> pending{window()->contentItem()};
        while (!pending.isEmpty()) {
            QQuickItem *item = pending.takeFirst();
            if (item->objectName() == QLatin1String("deviceRow") && item->isVisible())
                rows << item;
            pending += item->childItems();
        }
        QCOMPARE(rows.size(), 2);
        QQuickItem *hereName = findIn(rows[0], "deviceName");
        QQuickItem *hereDetail = findIn(rows[0], "deviceDetail");
        QVERIFY(hereName && hereDetail);
        QCOMPARE(hereName->property("text").toString(), QStringLiteral("This device"));
        QCOMPARE(hereDetail->property("text").toString(), QStringLiteral("f00dfeed"));
        QVERIFY(hereDetail->mapToScene(QPointF(0, 0)).y() > hereName->mapToScene(QPointF(0, 0)).y());
        QVERIFY(!findIn(rows[0], "removeDevice"));
        QCOMPARE(findIn(rows[1], "deviceName")->property("text").toString(), QStringLiteral("0a1b2c3d"));
        QCOMPARE(findIn(rows[1], "deviceDetail")->property("text").toString(), QStringLiteral("Not signed in recently"));
        QQuickItem *signOut = findIn(rows[1], "removeDevice");
        QVERIFY(signOut);
        QVERIFY(signOut->property("danger").toBool());
    }

    void showTheIntroductionAgainOpensTheReplay()
    {
        startSignedIn();
        nav->navigateTo("settings-page");
        QTRY_VERIFY(findVisible("replayIntro"));
        QTRY_VERIFY(profile->loaded());
        settle();
        click(find("replayIntro"));
        QTRY_VERIFY(findVisible("introPage"));
        QCOMPARE(nav->currentPage(), QStringLiteral("intro-page"));
    }

    // ---- The Intro ----

    void aPendingIntroShowsAfterSignIn()
    {
        startInTheIntro();
        QVERIFY(findVisible("introSkip"));
        QCOMPARE(find("introStep")->property("step").toInt(), 0);
    }

    void theAnswersAreSavedOnceAndTheSuggestedStarterShows()
    {
        startInTheIntro();
        walkToTheStarter();
        QCOMPARE(requestsTo("PUT", "/profile").size(), 1);
        QCOMPARE(lastBodyTo("PUT", "/profile"),
                 QJsonObject({{"daysPerWeek", 4}, {"equipment", QJsonArray{"dumbbell", "bodyweight", "bench"}},
                              {"goal", "muscle"}}));
        QCOMPARE(find("introStarterTitle")->property("text").toString(), QStringLiteral("Upper/Lower"));
        QCOMPARE(countVisible("introPreviewRoutine"), 2);
        QVERIFY(findVisible("introMissing"));
    }

    void useThisAdoptsAndLandsOnToday()
    {
        startInTheIntro();
        server->methodResponses["POST " + path("/starters/upperLower/adopt")] = programJson();
        walkToTheStarter();
        click(find("introUseThis"));
        QTRY_COMPARE(requestsTo("POST", "/starters/upperLower/adopt").size(), 1);
        QTRY_COMPARE(lastBodyTo("PUT", "/profile"), QJsonObject({{"introState", "done"}}));
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("today-page"));
        QTRY_VERIFY(findVisible("navShell"));
    }

    void tweakItFirstOpensTheFirstRoutine()
    {
        startInTheIntro();
        server->methodResponses["POST " + path("/starters/upperLower/adopt")] = programJson();
        walkToTheStarter();
        click(find("introTweak"));
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("routine-page"));
        QCOMPARE(programs->currentRoutineId(), 50);
    }

    void buildMyOwnMakesAnEmptyProgram()
    {
        startInTheIntro();
        server->methodResponses["POST " + path("/programs")] = programJson();
        walkToTheStarter();
        click(find("introBuildOwn"));
        QTRY_COMPARE(lastBodyTo("POST", "/programs"), QJsonObject({{"title", "My program"}}));
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("programs-page"));
    }

    void skipFirstTimeMarksItSkippedAndMakesAnEmptyProgram()
    {
        startInTheIntro();
        server->methodResponses["POST " + path("/programs")] = programJson();
        click(find("introSkip"));
        QTRY_COMPARE(lastBodyTo("PUT", "/profile"), QJsonObject({{"introState", "skipped"}}));
        QTRY_COMPARE(lastBodyTo("POST", "/programs"), QJsonObject({{"title", "My program"}}));
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("programs-page"));
    }

    void aReplaysSkipChangesNothing()
    {
        startSignedIn();
        nav->navigateTo("intro-page");
        QTRY_VERIFY(findVisible("introPage"));
        click(find("introNext"));
        QTRY_VERIFY(findVisible("introDays-4"));
        click(find("introSkip"));
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("settings-page"));
        QVERIFY(requestsTo("PUT", "/profile").isEmpty());
        QVERIFY(requestsTo("POST", "/programs").isEmpty());
    }

    void aStarterWithNothingInTheCatalogSaysSo()
    {
        startInTheIntro();
        server->responses[path("/starters")] = startersJson(false);
        walkToTheStarter();
        QVERIFY(findVisible("introUnavailable"));
        QVERIFY(!find("introUseThis")->isEnabled());
        QVERIFY(find("introBuildOwn")->isEnabled());
    }

    void anyoneElsesSaveNeverMovesTheIntro()
    {
        startInTheIntro();
        walkToTheStarter();
        // A program made elsewhere (Programs' own page, say) must not look like this page's Build my own.
        programs->create(QStringLiteral("Elsewhere"));
        QTRY_VERIFY(!requestsTo("POST", "/programs").isEmpty());
        QTest::qWait(300);
        QVERIFY(findVisible("introPage"));
    }

    void theIntroUsesTheSameSplit()
    {
        startInTheIntro();
        window()->resize(1100, 700);
        settle();
        QQuickItem *art = findVisible("splitArt");
        QVERIFY(art);
        QQuickItem *title = findVisible("introTitle");
        QVERIFY(title);
        QCOMPARE(title->property("text").toString(), QStringLiteral("Welcome to Pride"));
        QVERIFY(title->mapToScene(QPointF(title->width(), 0)).x() <= art->width());
        // The step and its foot are on the right: Back on the left of the foot, Skip on its right with Next beside it.
        for (const char *name : {"introNext", "introSkip"}) {
            QQuickItem *button = findVisible(name);
            QVERIFY2(button, name);
            QVERIFY2(button->mapToScene(QPointF(0, 0)).x() >= art->width(), name);
            QVERIFY2(button->mapToScene(QPointF(button->width(), 0)).x() <= window()->width(), name);
        }
        QVERIFY(find("introSkip")->x() > find("introNext")->x());
        // Each step's title moves to the left side with it.
        click(find("introNext"));
        QTRY_COMPARE(find("introTitle")->property("text").toString(), QStringLiteral("How many days a week can you train?"));
        QVERIFY(findVisible("introDays-4")->mapToScene(QPointF(0, 0)).x() >= art->width());
        click(find("introBack"));
        QTRY_COMPARE(find("introTitle")->property("text").toString(), QStringLiteral("Welcome to Pride"));
        walkToTheStarter();
        QCOMPARE(find("introTitle")->property("text").toString(), QStringLiteral("Here's a place to start"));
        for (const char *name : {"introUseThis", "introTweak", "introBuildOwn"}) {
            QQuickItem *button = findVisible(name);
            QVERIFY2(button, name);
            QVERIFY2(button->mapToScene(QPointF(0, 0)).x() >= art->width(), name);
            QVERIFY2(button->mapToScene(QPointF(button->width(), 0)).x() <= window()->width(), name);
        }
    }

    void anUnknownDeviceShowsTheForm()
    {
        server->responses[path("/device/identify")] = R"({"status":"new"})";
        start();
        QTRY_VERIFY(findVisible("usernameField"));
        QVERIFY(!findVisible("catalogPage"));
        QVERIFY(!findVisible("keyField"));
    }

    void aWrongPasswordSaysSo()
    {
        server->responses[path("/device/identify")] = R"({"status":"new"})";
        server->statuses[path("/auth")] = 401;
        server->responses[path("/auth")] = R"({"status":"invalid_credentials","message":"invalid_credentials"})";
        start();
        QTRY_VERIFY(findVisible("usernameField"));
        click(find("usernameField"));
        type("stub");
        click(find("passwordField"));
        type("nope-nope-nope");
        click(find("loginButton"));
        QTRY_VERIFY(findVisible("loginError"));
        QCOMPARE(find("loginError")->property("text").toString(), QStringLiteral("Wrong username or password"));
    }

    void signingUpSendsTheKey()
    {
        server->responses[path("/device/identify")] = R"({"status":"new"})";
        server->responses[path("/auth")] = signedIn;
        start();
        QTRY_VERIFY(findVisible("usernameField"));
        click(find("usernameField"));
        type("newbie");
        click(find("passwordField"));
        type("long-enough");
        click(find("keyBox"));
        QTRY_VERIFY(findVisible("keyField"));
        click(find("keyField"));
        type("stub-key");
        click(find("loginButton"));
        QTRY_VERIFY(findVisible("todayPage"));
        QCOMPARE(lastBodyTo("/auth").value("key").toString(), QStringLiteral("stub-key"));
        QCOMPARE(lastBodyTo("/auth").value("username").toString(), QStringLiteral("newbie"));
    }

    void aShortPasswordIsCaughtBeforeAnythingIsSent()
    {
        server->responses[path("/device/identify")] = R"({"status":"new"})";
        start();
        QTRY_VERIFY(findVisible("usernameField"));
        click(find("usernameField"));
        type("newbie");
        click(find("passwordField"));
        type("short");
        click(find("keyBox"));
        QTRY_VERIFY(findVisible("keyField"));
        click(find("keyField"));
        type("stub-key");
        click(find("loginButton"));
        QTRY_VERIFY(findVisible("loginError"));
        QCOMPARE(find("loginError")->property("text").toString(), QStringLiteral("A password is 8 to 256 characters"));
        QVERIFY(requestsTo("/auth").isEmpty());
    }

    void aTakenUsernameIsWordedByThePage()
    {
        server->responses[path("/device/identify")] = R"({"status":"new"})";
        server->statuses[path("/auth")] = 409;
        server->responses[path("/auth")] = R"({"status":"username_taken","message":"username_taken"})";
        start();
        QTRY_VERIFY(findVisible("usernameField"));
        click(find("usernameField"));
        type("taken");
        click(find("passwordField"));
        type("long-enough");
        click(find("keyBox"));
        QTRY_VERIFY(findVisible("keyField"));
        click(find("keyField"));
        type("stub-key");
        click(find("loginButton"));
        QTRY_COMPARE(find("loginError")->property("text").toString(), QStringLiteral("That username is taken"));
    }

    void noServerAndNoAccountHereShowsTheConnectionScreen()
    {
        api->setBases(QString(), QStringLiteral("http://127.0.0.1:1/api/pride"));
        api->setPingDelays(60000, 60000);
        start();
        QTRY_VERIFY_WITH_TIMEOUT(findVisible("unreachable"), 10000);
        QVERIFY(!findVisible("usernameField"));
    }

    void signInIsASplitScreenWithTheFormOnTheRight()
    {
        server->responses[path("/device/identify")] = R"({"status":"new"})";
        start();
        window()->resize(1280, 800);
        QTRY_VERIFY(findVisible("usernameField"));
        settle();
        QQuickItem *art = findVisible("splitArt");
        QQuickItem *form = findVisible("splitForm");
        QVERIFY(art && form);
        QCOMPARE(qRound(art->width()), qRound(1280 * 0.55));
        QCOMPARE(qRound(form->width()), 360);
        QVERIFY(form->mapToScene(QPointF(0, 0)).x() >= art->width());
        QVERIFY(find("usernameField")->mapToScene(QPointF(0, 0)).x() >= art->width());
        QCOMPARE(find("loginTitle")->property("text").toString(), QStringLiteral("Sign in"));
        QCOMPARE(find("loginTagline")->property("text").toString(), QStringLiteral("Where do you stand?"));
        QQuickItem *pride = findVisible("splitHeading");
        QVERIFY(pride);
        QCOMPARE(pride->property("text").toString(), QStringLiteral("Pride"));
        QVERIFY(pride->mapToScene(QPointF(pride->width(), 0)).x() <= art->width());
        QCOMPARE(pride->property("font").value<QFont>().pixelSize(), 88);
        // The size step: a wide window makes both sides a step larger.
        window()->resize(2560, 1440);
        QTRY_COMPARE(qRound(form->width()), 468);                                   // 360 * 1.3
        QTRY_COMPARE(pride->property("font").value<QFont>().pixelSize(), 114);      // 88 * 1.3 = 114.4
    }

    void signInFitsTheNarrowestWindow()
    {
        server->responses[path("/device/identify")] = R"({"status":"new"})";
        start();
        window()->resize(1100, 700);
        QTRY_VERIFY(findVisible("usernameField"));
        click(find("keyBox"));
        QTRY_VERIFY(findVisible("keyField"));
        settle();
        const qreal artRight = find("splitArt")->width();
        for (const char *name : {"usernameField", "passwordField", "keyField", "keyBox", "loginButton"}) {
            QQuickItem *item = find(name);
            QVERIFY2(item, name);
            QVERIFY2(item->mapToScene(QPointF(0, 0)).x() >= artRight, name);
            QVERIFY2(item->mapToScene(QPointF(item->width(), 0)).x() <= window()->width(), name);
        }
    }

    void signingOutReturnsToSignIn()
    {
        startSignedIn();
        click(find("railSignOut"));
        QTRY_VERIFY(findVisible("loginPage"));
        QTRY_COMPARE(requestsTo("/signout").size(), 1);
        QVERIFY(!session->authenticated());
    }

    void theBannerShowsWhileTheServerIsAway()
    {
        // The tunnel's own page for a server that is down: the app is offline, and says so under the top bar.
        server->statuses[path("/catalog")] = 502;
        server->responses[path("/catalog")] = "<html>origin unreachable</html>";
        nav->setStartPage("catalog-page");
        start();
        QTRY_VERIFY(findVisible("catalogPage"));
        QTRY_VERIFY(findVisible("offlineBanner"));
    }

    void theBannerIsHiddenWhileOnline()
    {
        startSignedIn();
        QVERIFY(find("offlineBanner"));
        QVERIFY(!findVisible("offlineBanner"));
    }

    void aSessionEndedMidwayReturnsToSignIn()
    {
        startSignedIn();
        server->statuses[path("/catalog")] = 401;
        server->responses[path("/catalog")] = R"({"status":"error","message":"not signed in"})";
        exercises->refresh();
        QTRY_VERIFY(findVisible("loginPage"));
        QVERIFY(!session->authenticated());
    }

    // ---- The Catalog page ----

    void theCatalogNeverSaysUnavailableBeforeItsFirstAnswer()
    {
        server->holdNext[path("/catalog")] = 1;
        nav->setStartPage("catalog-page");
        start();
        QTRY_VERIFY(findVisible("catalogPage"));
        QTRY_COMPARE(requestsTo("/catalog").size(), 1);
        QVERIFY(findVisible("catalogLoading"));
        QVERIFY(!findVisible("catalogUnavailable"));
        server->releaseHeld();
        QTRY_COMPARE(countVisible("exerciseTile"), 3);
    }

    void theTilesAreTheShownCatalog()
    {
        startSignedIn();
        QTRY_COMPARE(countVisible("exerciseTile"), 3);
        QCOMPARE(find("catalogCount")->property("text").toString(), QStringLiteral("3 exercises"));
    }

    void aFilterChipNarrowsTheTilesAndResetBringsThemBack()
    {
        startSignedIn();
        QTRY_VERIFY(findVisible("chip-equipment-barbell"));
        click(find("chip-equipment-barbell"));
        QTRY_COMPARE(countVisible("exerciseTile"), 1);
        QCOMPARE(find("catalogCount")->property("text").toString(), QStringLiteral("1 of 3 exercises"));
        QTRY_VERIFY(findVisible("resetFilters"));
        click(find("resetFilters"));
        QTRY_COMPARE(countVisible("exerciseTile"), 3);
        QVERIFY(!findVisible("resetFilters"));
    }

    void typingNarrowsByName()
    {
        startSignedIn();
        click(find("catalogFilterField"));
        type("curl");
        QTRY_COMPARE(countVisible("exerciseTile"), 1);
        QCOMPARE(catalog->text(), QStringLiteral("curl"));
    }

    void nothingMatchingSaysSo()
    {
        startSignedIn();
        click(find("catalogFilterField"));
        type("zzz");
        QTRY_VERIFY(findVisible("nothingMatches"));
        QCOMPARE(countVisible("exerciseTile"), 0);
    }

    void anEmptyCatalogWithNoServerSaysSo()
    {
        // This account signed in here before, but the catalog never arrived, and now there is no server: an offline
        // start on nothing. The page says so and offers Try again, never an empty grid with no words.
        accounts->open(7, "stub");
        accounts->close();
        api->setBases(QString(), QStringLiteral("http://127.0.0.1:1/api/pride"));
        api->setPingDelays(60000, 60000);
        nav->setStartPage("catalog-page");
        start();
        QTRY_VERIFY_WITH_TIMEOUT(findVisible("catalogUnavailable"), 10000);
        QVERIFY(findVisible("catalogRetry"));
        QVERIFY(!findVisible("filterPanel"));
        QCOMPARE(countVisible("exerciseTile"), 0);
    }

    void aPictureThatDoesNotComeShowsThePlaceholder()
    {
        server->statuses[path("/pictures/0123456789abcdef0123.jpg")] = 404;
        startSignedIn();
        QTRY_COMPARE(countVisible("exerciseTile"), 3);
        QTRY_COMPARE(requestsTo("/pictures/0123456789abcdef0123.jpg").size(), 1);
        QTest::qWait(200);
        // Every tile shows the placeholder: Barbell Curl's picture failed, the other two have none.
        QCOMPARE(countVisible("picturePlaceholder"), 3);
    }

    void aPictureThatComesReplacesThePlaceholder()
    {
        server->responses[path("/pictures/0123456789abcdef0123.jpg")] = pictureBytes();
        startSignedIn();
        QTRY_COMPARE(countVisible("picture"), 1);
        QCOMPARE(countVisible("picturePlaceholder"), 2);
        QVERIFY(QFile::exists(dataDir + "/catalog/pictures/" + pictureOne));
    }

    void theCatalogTilesFillTheRowAndNeverPassSixColumns()
    {
        startSignedIn();
        QTRY_COMPARE(countVisible("exerciseTile"), 3);
        QQuickItem *grid = find("catalogGrid");
        QVERIFY(grid);
        struct Size { int width, height, columns; };
        // The laptop (3), the narrowest window (2), a maximised 27" (6, about 320px each once the size step makes the
        // minimum 312px), and a window so wide that 9 would fit at the minimum: still 6.
        for (const Size &size : {Size{1280, 800, 3}, Size{1100, 700, 2}, Size{2560, 1440, 6}, Size{3840, 2160, 6}}) {
            window()->resize(size.width, size.height);
            settle();
            QTRY_COMPARE(grid->property("columns").toInt(), size.columns);
            const int gap = preferences->property("sGapM").toInt();
            const int cell = qRound(grid->property("cellWidth").toReal());
            QQuickItem *tile = find("exerciseTile");
            QVERIFY(tile);
            // Every tile grows to share the row: the columns use the grid's whole width, less than a pixel each left.
            QCOMPARE(qRound(tile->width()), cell - gap);
            QVERIFY2(grid->width() - size.columns * cell < size.columns, qPrintable(QString::number(size.width)));
            // ... and never shrinks below the minimum tile width.
            QVERIFY2(tile->width() >= preferences->property("sTile").toInt(), qPrintable(QString::number(size.width)));
            // The picture keeps 4:3.
            QQuickItem *picture = findIn(tile, "exerciseTilePicture");
            QVERIFY(picture);
            QVERIFY(qAbs(picture->height() - picture->width() * 0.75) <= 1);
        }

        // At the narrowest window the heading row keeps Add my own exercise and Narrow by name, clear of the title and
        // inside the window.
        window()->resize(1100, 700);
        settle();
        QQuickItem *title = find("catalogTitle");
        QTRY_COMPARE(grid->property("columns").toInt(), 2);
        const QRectF titleRect = title->mapRectToScene(QRectF(0, 0, title->width(), title->height()));
        for (const char *name : {"addOwnExercise", "catalogFilterField"}) {
            QQuickItem *control = findVisible(name);
            QVERIFY2(control, name);
            const QRectF rect = control->mapRectToScene(QRectF(0, 0, control->width(), control->height()));
            QVERIFY2(!rect.intersects(titleRect), name);
            QVERIFY2(rect.right() <= window()->width(), name);
        }
    }

    void aLongNameWrapsToTwoLinesInsideItsTile()
    {
        // Review focus 3: the spec's two long names, as own exercises (no pictures), at the narrowest window.
        server->responses[path("/exercises")] = "{\"status\":\"ok\",\"data\":["
                                                + sandbag(900, "Dumbbell Seated One-Leg Calf Raise") + ","
                                                + sandbag(901, "Barbell Bench Press - Medium Grip") + "]}";
        startSignedIn();
        QTRY_COMPARE(catalog->own().size(), 2);
        window()->resize(1100, 700);
        QTRY_VERIFY(countVisible("exerciseTile") >= 4);
        settle();
        // The grid makes the tiles in and near view (5 tiles, 2 columns: the long names are on the first two rows).
        QStringList checked;
        QList<QQuickItem *> pending{window()->contentItem()};
        while (!pending.isEmpty()) {
            QQuickItem *item = pending.takeFirst();
            pending += item->childItems();
            if (item->objectName() != QLatin1String("exerciseTile") || !item->isVisible())
                continue;
            QQuickItem *name = findIn(item, "exerciseTileName");
            QQuickItem *caption = findIn(item, "exerciseTileCaption");
            QVERIFY(name && caption);
            const QString text = name->property("text").toString();
            const QRectF tileRect = item->mapRectToScene(QRectF(0, 0, item->width(), item->height()));
            const QRectF nameRect = name->mapRectToScene(QRectF(0, 0, name->width(), name->height()));
            const QRectF captionRect = caption->mapRectToScene(QRectF(0, 0, caption->width(), caption->height()));
            QVERIFY2(name->property("lineCount").toInt() <= 2, qPrintable(text));
            QVERIFY2(tileRect.contains(nameRect), qPrintable(text));
            QVERIFY2(nameRect.bottom() <= captionRect.top(), qPrintable(text));
            QVERIFY2(captionRect.bottom() <= tileRect.bottom(), qPrintable(text));
            checked << text;
        }
        QVERIFY(checked.contains(QStringLiteral("Dumbbell Seated One-Leg Calf Raise")));
        QVERIFY(checked.contains(QStringLiteral("Barbell Bench Press - Medium Grip")));
    }

    // ---- The Exercise page ----

    void aTileOpensItsExercise()
    {
        startSignedIn();
        click(find("catalogFilterField"));
        type("curl");
        QTRY_COMPARE(countVisible("exerciseTile"), 1);
        click(find("exerciseTile"));
        QTRY_VERIFY(findVisible("exercisePage"));
        QCOMPARE(find("exerciseName")->property("text").toString(), QStringLiteral("Barbell Curl"));
        QCOMPARE(find("exercisePrimary")->property("text").toString(), QStringLiteral("Biceps"));
        QCOMPARE(find("exerciseSecondary")->property("text").toString(), QStringLiteral("Forearms"));
        QCOMPARE(find("exerciseEquipment")->property("text").toString(), QStringLiteral("Barbell"));
        QCOMPARE(countVisible("exerciseStep"), 3);
        QVERIFY(find("exerciseCredit")->property("text").toString().contains(QStringLiteral("public domain")));
        QVERIFY(!findVisible("exerciseGone"));
    }

    void theSecondPictureIsOneClickAway()
    {
        startSignedIn();
        catalog->open(1);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("pictureThumb1"));
        QCOMPARE(find("exercisePicture")->property("name").toString(), pictureOne);
        click(find("pictureThumb1"));
        QTRY_COMPARE(find("exercisePicture")->property("name").toString(), pictureTwo);
    }

    void anExercisesPageShowsItsRecordsAndLastWorkouts()
    {
        server->responses[path("/progress/1")] = seriesJson();
        startSignedIn();
        catalog->open(1);
        nav->navigateTo("exercise-page");
        QTRY_COMPARE(countVisible("exerciseRecord"), 2);
        QCOMPARE(find("exerciseRecord")->property("text").toString(), QStringLiteral("Heaviest: 140 lb × 8"));
        QCOMPARE(countVisible("exerciseRecent"), 1);
        QCOMPARE(find("exerciseRecent")->property("text").toString(), QStringLiteral("Mon 16 Nov · 140 × 8"));
        QVERIFY(!findVisible("exerciseNoHistory"));
    }

    void anExerciseNeverLoggedSaysSo()
    {
        server->responses[path("/progress/5")] = R"({"status":"ok","data":{"exerciseId":5,"measure":"weight_reps","units":"lb","points":[],"records":[],"recent":[]}})";
        startSignedIn();
        catalog->open(5);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("exerciseNoHistory"));
        QCOMPARE(find("exerciseNoHistory")->property("text").toString(),
                 QStringLiteral("Not logged yet. Its records start with the first workout."));
        QCOMPARE(countVisible("exerciseRecord"), 0);
    }

    void anExerciseWithoutPicturesShowsThePlaceholder()
    {
        startSignedIn();
        catalog->open(5);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("exercisePage"));
        QCOMPARE(find("exercisePicture")->property("name").toString(), QString());
        QVERIFY(findIn(find("exercisePicture"), "picturePlaceholder", true));
        QVERIFY(!findVisible("pictureThumb0"));
        QVERIFY(findVisible("exerciseNoSteps"));
        QVERIFY(!findVisible("exerciseSecondary"));
    }

    void anExerciseThatLeftTheCatalogStillOpensAndSaysSo()
    {
        startSignedIn();
        catalog->open(9);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("exerciseGone"));
        QCOMPARE(find("exerciseName")->property("text").toString(), QStringLiteral("Old Row"));
    }

    void anExerciseNotInTheCatalogSaysSo()
    {
        startSignedIn();
        catalog->open(999);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("exerciseMissing"));
        QVERIFY(!findVisible("exerciseName"));
        QVERIFY(findVisible("exerciseBack"));
    }

    void backReturnsToTheCatalog()
    {
        startSignedIn();
        click(find("chip-equipment-barbell"));
        QTRY_COMPARE(countVisible("exerciseTile"), 1);
        click(find("exerciseTile"));
        QTRY_VERIFY(findVisible("exercisePage"));
        click(find("exerciseBack"));
        QTRY_VERIFY(findVisible("catalogPage"));
        // The filters are as they were left.
        QTRY_COMPARE(countVisible("exerciseTile"), 1);
    }

    void thePictureFillsItsFrameAndRealThumbnailsSwitchIt()
    {
        startSignedIn();
        catalog->open(1);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("exercisePicture"));
        settle();
        QQuickItem *picture = find("exercisePicture");
        // About 55 : 45 of the page column (1.25 : 1) beside a 40px gap (scaled); the column is capped at sMaxContent.
        const auto expectedWidth = [&] {
            const qreal scale = preferences->sizeScale();
            const qreal column = qMin(find("exercisePage")->width() - 4 * preferences->property("sGapL").toInt(),
                                      qreal(preferences->property("sMaxContent").toInt()));
            return qRound((column - qRound(40 * scale)) * 1.25 / 2.25);
        };
        // 1600 wide (the fixture's window): 767px, in a 3:2 frame the picture fills with no dark bands.
        QTRY_COMPARE(qRound(picture->width()), expectedWidth());
        QCOMPARE(qRound(picture->height()), qRound(picture->width() * 2 / 3));
        QCOMPARE(picture->property("fillMode").toInt(), 2);    // Image.PreserveAspectCrop
        const int base = qRound(picture->width());
        // The facts sit to its right.
        QVERIFY(find("exerciseName")->mapToScene(QPointF(0, 0)).x()
                >= picture->mapToScene(QPointF(picture->width(), 0)).x());

        // Real thumbnails, 120px wide at base (3:2), replace the "1 of 2" chips; the current one is marked.
        QQuickItem *first = find("pictureThumb0");
        QQuickItem *second = find("pictureThumb1");
        QVERIFY(first && second);
        QVERIFY(!find("pictureChip0"));
        QCOMPARE(qRound(first->width()), 120);
        QCOMPARE(qRound(first->height()), 80);
        QVERIFY(first->property("current").toBool());
        QVERIFY(!second->property("current").toBool());
        click(second);
        QTRY_COMPARE(picture->property("name").toString(), pictureTwo);
        QVERIFY(second->property("current").toBool());
        QVERIFY(!first->property("current").toBool());

        // On a maximised 27" the size step and the wider column make it bigger (1242px).
        window()->resize(2560, 1440);
        QTRY_COMPARE(preferences->sizeScale(), 1.3);
        QTRY_COMPARE(qRound(picture->width()), expectedWidth());
        QVERIFY(qRound(picture->width()) > base);
        QCOMPARE(qRound(picture->height()), qRound(picture->width() * 2 / 3));
        QTRY_COMPARE(qRound(first->width()), 156);           // 120 × 1.3
    }

    void anExerciseWithNoPicturesFillsItsFrameWithThePlaceholder()
    {
        // Review focus 4, at the narrowest window (review focus 2).
        startSignedIn();
        window()->resize(1100, 700);
        catalog->open(5);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("exercisePicture"));
        settle();
        QQuickItem *frame = find("exercisePicture");
        QQuickItem *placeholder = findIn(frame, "picturePlaceholder", true);
        QVERIFY(placeholder);
        // The frame keeps its whole 3:2 slot with nothing to show (489 × 326 here).
        const qreal column = qMin(find("exercisePage")->width() - 4 * preferences->property("sGapL").toInt(),
                                  qreal(preferences->property("sMaxContent").toInt()));
        QTRY_COMPARE(qRound(frame->width()), qRound((column - 40) * 1.25 / 2.25));
        QCOMPARE(qRound(frame->height()), qRound(frame->width() * 2 / 3));
        // The placeholder follows the slot's size and sits in its middle.
        QVERIFY(qAbs(placeholder->width() - qMin(frame->width(), frame->height()) * 0.35) <= 1);
        const QPointF centre = placeholder->mapToItem(frame, QPointF(placeholder->width() / 2, placeholder->height() / 2));
        QVERIFY(qAbs(centre.x() - frame->width() / 2) <= 1);
        QVERIFY(qAbs(centre.y() - frame->height() / 2) <= 1);
        // No pictures, so no thumbnails; the facts column beside it still has room to read.
        QVERIFY(!findVisible("pictureThumb0"));
        QVERIFY(find("exerciseName")->width() >= 300);
    }

    void theFactsAreChipsWithTheMainMuscleFilledAndTheStepsBelow()
    {
        startSignedIn();
        catalog->open(1);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("exercisePrimary"));
        settle();
        const auto chips = [&](const char *group) {
            QList<QQuickItem *> found;
            QList<QQuickItem *> pending{find(group)};
            while (!pending.isEmpty()) {
                QQuickItem *item = pending.takeFirst();
                if (item->objectName() == QLatin1String("factChip") && item->isVisible())
                    found << item;
                pending += item->childItems();
            }
            return found;
        };
        const QColor subtle = preferences->property("accentSubtle").value<QColor>();
        // Works: the main muscle, filled; Also works and Equipment outlined.
        QCOMPARE(chips("exercisePrimary").size(), 1);
        QCOMPARE(chips("exercisePrimary").first()->property("text").toString(), QStringLiteral("Biceps"));
        QCOMPARE(chips("exercisePrimary").first()->property("color").value<QColor>(), subtle);
        QCOMPARE(chips("exerciseSecondary").size(), 1);
        QVERIFY(chips("exerciseSecondary").first()->property("color").value<QColor>() != subtle);
        QCOMPARE(chips("exerciseEquipment").size(), 1);
        QCOMPARE(chips("exerciseEquipment").first()->property("text").toString(), QStringLiteral("Barbell"));
        // The level, measure and region as chips under the name.
        QCOMPARE(chips("exerciseSummary").size(), 3);
        QCOMPARE(chips("exerciseSummary").at(1)->property("text").toString(), QStringLiteral("Weight × reps"));
        // Add to a routine… is the page's main button, under the summary.
        QQuickItem *add = find("addToRoutine");
        QVERIFY(add->property("primary").toBool());
        QVERIFY(add->mapToScene(QPointF(0, 0)).y() > find("exerciseSummary")->mapToScene(QPointF(0, 0)).y());
        // How it's done sits below both columns, from the pictures' left edge, at a readable width.
        QQuickItem *step = find("exerciseStep");
        QQuickItem *picture = find("exercisePicture");
        QQuickItem *equipment = find("exerciseEquipment");
        const qreal stepTop = step->mapToScene(QPointF(0, 0)).y();
        QVERIFY(stepTop > picture->mapToScene(QPointF(0, picture->height())).y());
        QVERIFY(stepTop > equipment->mapToScene(QPointF(0, equipment->height())).y());
        QVERIFY(step->width() <= qRound(900 * preferences->sizeScale()));
        QCOMPARE(qRound(step->mapToScene(QPointF(0, 0)).x()), qRound(picture->mapToScene(QPointF(0, 0)).x()));
        // The credit comes last.
        QQuickItem *credit = find("exerciseCredit");
        QVERIFY(credit->mapToScene(QPointF(0, 0)).y() > stepTop);
    }

    // ---- The Routine editor ----

    void startInTheEditor(const QByteArray &answer = QByteArray(), int rows = 1)
    {
        server->responses[path("/programs")] = twoPrograms();
        server->responses[path("/programs/5")] = answer.isEmpty() ? programJson() : answer;
        start();
        QTRY_VERIFY(findVisible("todayPage"));
        programs->open(5);
        QTRY_COMPARE(programs->currentId(), 5);
        programs->openRoutine(50);
        nav->navigateTo("routine-page");
        QTRY_VERIFY(findVisible("routinePage"));
        QTRY_COMPARE(countVisible("itemRow"), rows);
    }
    void replaceText(const char *name, const QString &text)
    {
        click(find(name));
        QTest::keyClick(window(), Qt::Key_A, Qt::ControlModifier);
        type(text);
        QTest::keyClick(window(), Qt::Key_Return);
    }

    // Upper's curl as a ramp: 135 × 10–12, 155 × 8–10, 175 × 6–8 (routine planning spec §1).
    static QByteArray rampProgramJson()
    {
        QByteArray program = programJson();
        program.replace(R"("sets":3,"repsMin":8,"repsMax":12,"targetWeight":135,)",
                        R"("sets":3,"repsMin":null,"repsMax":null,"targetWeight":null,)");
        program.replace(R"("restSeconds":90,"note":null}]},)",
                        R"("restSeconds":90,"note":null,"ramp":[{"repsMin":10,"repsMax":12,"targetWeight":135},)"
                        R"({"repsMin":8,"repsMax":10,"targetWeight":155},{"repsMin":6,"repsMax":8,"targetWeight":175}]}]},)");
        return program;
    }

    // Types into the n-th visible field of that name (the ramp's lines share their objectNames).
    void replaceNth(const char *name, int n, const QString &text)
    {
        const QList<QQuickItem *> fields = visibleItems(QLatin1String(name));
        QVERIFY(fields.size() > n);
        click(fields[n]);
        QTest::keyClick(window(), Qt::Key_A, Qt::ControlModifier);
        type(text);
        QTest::keyClick(window(), Qt::Key_Return);
    }

    void theEditorShowsItsItems()
    {
        startInTheEditor();
        QCOMPARE(find("routineNameField")->property("text").toString(), QStringLiteral("Upper"));
        QCOMPARE(find("itemName")->property("text").toString(), QStringLiteral("Barbell Curl"));
        QCOMPARE(find("itemSets")->property("text").toString(), QStringLiteral("3"));
        QCOMPARE(find("itemWeight")->property("text").toString(), QStringLiteral("135"));
        QCOMPARE(find("itemRest")->property("text").toString(), QStringLiteral("1:30"));
        QVERIFY(!findVisible("itemGone"));
    }

    void changingOneFieldSendsTheWholeRow()
    {
        startInTheEditor();
        server->methodResponses["PUT " + path("/routine-items/500")] = programJson();
        replaceText("itemSets", "4");
        QTRY_COMPARE(requestsTo("PUT", "/routine-items/500").size(), 1);
        const QJsonObject sent = lastBodyTo("PUT", "/routine-items/500");
        QCOMPARE(sent.value("sets").toInt(), 4);
        QCOMPARE(sent.value("repsMin").toInt(), 8);
        QCOMPARE(sent.value("targetWeight").toDouble(), 135.0);
        QCOMPARE(sent.value("targetUnit").toString(), QStringLiteral("lb"));
        QCOMPARE(sent.value("restSeconds").toInt(), 90);
        QVERIFY(sent.contains("note") && sent.value("note").isNull());
    }

    void aPlainItemSendsNoRamp()
    {
        startInTheEditor();
        server->methodResponses["PUT " + path("/routine-items/500")] = programJson();
        replaceText("itemSets", "4");
        QTRY_COMPARE(requestsTo("PUT", "/routine-items/500").size(), 1);
        const QJsonObject sent = lastBodyTo("PUT", "/routine-items/500");
        QVERIFY(sent.contains("ramp") && sent.value("ramp").isNull());
        // A plain item shows the toggle on Same every set and no set lines.
        QVERIFY(find("itemRampMode-same")->property("chosen").toBool());
        QCOMPARE(countVisible("rampLine"), 0);
    }

    void aRampShowsOneLinePerSet()
    {
        startInTheEditor(rampProgramJson());
        QVERIFY(find("itemRampMode-ramp")->property("chosen").toBool());
        QTRY_COMPARE(countVisible("rampLine"), 3);
        const QList<QQuickItem *> weights = visibleItems("rampWeight");
        QCOMPARE(weights.size(), 3);
        QCOMPARE(weights[0]->property("text").toString(), QStringLiteral("135"));
        QCOMPARE(weights[2]->property("text").toString(), QStringLiteral("175"));
        QCOMPARE(visibleItems("rampRepsMin")[1]->property("text").toString(), QStringLiteral("8"));
        QCOMPARE(visibleItems("rampSetLabel")[1]->property("text").toString(), QStringLiteral("Set 2"));
        // The row's own reps and weight give way to the lines; sets and rest stay.
        QVERIFY(!findVisible("itemRepsMin") && !findVisible("itemWeight"));
        QVERIFY(findVisible("itemSets") && findVisible("itemRest"));
    }

    void setBySetCopiesTheRowIntoEverySet()
    {
        startInTheEditor();
        server->methodResponses["PUT " + path("/routine-items/500")] = rampProgramJson();
        click(find("itemRampMode-ramp"));
        QTRY_COMPARE(requestsTo("PUT", "/routine-items/500").size(), 1);
        const QJsonObject sent = lastBodyTo("PUT", "/routine-items/500");
        QCOMPARE(sent.value("sets").toInt(), 3);
        QVERIFY(sent.value("repsMin").isNull() && sent.value("repsMax").isNull() && sent.value("targetWeight").isNull());
        QCOMPARE(sent.value("targetUnit").toString(), QStringLiteral("lb"));
        const QJsonArray ramp = sent.value("ramp").toArray();
        QCOMPARE(ramp.size(), 3);
        for (const QJsonValue &set : ramp)
            QCOMPARE(set.toObject(), QJsonObject({{"repsMin", 8}, {"repsMax", 12}, {"targetWeight", 135}}));
    }

    void oneSetsWeightSendsTheWholeRamp()
    {
        startInTheEditor(rampProgramJson());
        server->methodResponses["PUT " + path("/routine-items/500")] = rampProgramJson();
        QTRY_COMPARE(countVisible("rampLine"), 3);
        replaceNth("rampWeight", 1, "160");
        QTRY_COMPARE(requestsTo("PUT", "/routine-items/500").size(), 1);
        const QJsonArray ramp = lastBodyTo("PUT", "/routine-items/500").value("ramp").toArray();
        QCOMPARE(ramp.size(), 3);
        QCOMPARE(ramp[0].toObject().value("targetWeight").toDouble(), 135.0);
        QCOMPARE(ramp[1].toObject().value("targetWeight").toDouble(), 160.0);
        QCOMPARE(ramp[2].toObject().value("repsMin").toInt(), 6);
    }

    void moreSetsCopyTheLastAndFewerDropIt()
    {
        startInTheEditor(rampProgramJson());
        QByteArray four = rampProgramJson();
        four.replace(R"("sets":3,)", R"("sets":4,)");
        four.replace(R"({"repsMin":6,"repsMax":8,"targetWeight":175}])", R"({"repsMin":6,"repsMax":8,"targetWeight":175},)"
                                                                          R"({"repsMin":6,"repsMax":8,"targetWeight":175}])");
        server->methodResponses["PUT " + path("/routine-items/500")] = four;
        QTRY_COMPARE(countVisible("rampLine"), 3);
        replaceText("itemSets", "4");
        QTRY_COMPARE(requestsTo("PUT", "/routine-items/500").size(), 1);
        QJsonObject sent = lastBodyTo("PUT", "/routine-items/500");
        QCOMPARE(sent.value("sets").toInt(), 4);
        QJsonArray ramp = sent.value("ramp").toArray();
        QCOMPARE(ramp.size(), 4);
        QCOMPARE(ramp[3].toObject(), ramp[2].toObject());
        // The answer is the four-set ramp the server now holds (a program identical to the one on screen would not
        // rebuild the cards); two sets drop the last two lines.
        QTRY_COMPARE(countVisible("rampLine"), 4);
        replaceText("itemSets", "2");
        QTRY_COMPARE(requestsTo("PUT", "/routine-items/500").size(), 2);
        sent = lastBodyTo("PUT", "/routine-items/500");
        ramp = sent.value("ramp").toArray();
        QCOMPARE(ramp.size(), 2);
        QCOMPARE(ramp[1].toObject().value("targetWeight").toDouble(), 155.0);
    }

    void sameEverySetKeepsTheTopSet()
    {
        startInTheEditor(rampProgramJson());
        server->methodResponses["PUT " + path("/routine-items/500")] = programJson();
        QTRY_COMPARE(countVisible("rampLine"), 3);
        click(find("itemRampMode-same"));
        QTRY_COMPARE(requestsTo("PUT", "/routine-items/500").size(), 1);
        const QJsonObject sent = lastBodyTo("PUT", "/routine-items/500");
        QVERIFY(sent.value("ramp").isNull());
        QCOMPARE(sent.value("sets").toInt(), 3);
        QCOMPARE(sent.value("repsMin").toInt(), 6);
        QCOMPARE(sent.value("repsMax").toInt(), 8);
        QCOMPARE(sent.value("targetWeight").toDouble(), 175.0);
        QCOMPARE(sent.value("targetUnit").toString(), QStringLiteral("lb"));
    }

    void aBadSetIsCaughtUnderItsCard()
    {
        startInTheEditor(rampProgramJson());
        QTRY_COMPARE(countVisible("rampLine"), 3);
        replaceNth("rampRepsMin", 2, "9");
        QTRY_VERIFY(findVisible("itemError"));
        QVERIFY(requestsTo("PUT", "/routine-items/500").isEmpty());
        QCOMPARE(visibleItems("rampRepsMin")[2]->property("text").toString(), QStringLiteral("9"));
    }

    void setBySetOnAnItemWithNoWeightAsksForEverySetsWeight()
    {
        // New items have no target weight; copying that into every set of a weight x reps item is refused in its own
        // words, at the first set line, and nothing is sent.
        QByteArray program = programJson();
        program.replace(R"("targetWeight":135,
  "targetUnit":"lb")", R"("targetWeight":null,"targetUnit":null)");
        QVERIFY(!program.contains(R"("targetWeight":135)"));
        startInTheEditor(program);
        click(find("itemRampMode-ramp"));
        QTRY_COMPARE(countVisible("rampLine"), 3);
        QTRY_COMPARE(countVisible("rampLineError"), 1);
        QCOMPARE(find("rampLineError")->property("text").toString(), QStringLiteral("Give every set a weight"));
        // It sits under the first set's line, above the second's.
        const QList<QQuickItem *> labels = visibleItems("rampSetLabel");
        const qreal errorY = find("rampLineError")->mapToScene(QPointF(0, 0)).y();
        QVERIFY(errorY > labels[0]->mapToScene(QPointF(0, 0)).y());
        QVERIFY(errorY < labels[1]->mapToScene(QPointF(0, 0)).y());
        QVERIFY(!findVisible("itemError"));
        QVERIFY(requestsTo("PUT", "/routine-items/500").isEmpty());
    }

    void aTimeExerciseHasNoToggle()
    {
        // This test's own catalog adds Plank (id 6, measured by time); the shared catalogJson() is left alone, so
        // the Catalog page's tile counts do not change.
        QByteArray withPlank = catalogJson();
        withPlank.replace(R"("steps":["Hang.","Pull."],"pictures":[]}]}})",
                          R"("steps":["Hang.","Pull."],"pictures":[]},
 {"id":6,"key":"Plank","source":"free-exercise-db","licence":"Unlicense","name":"Plank",
  "category":"strength","level":"beginner","measure":"time","region":"full","removed":false,
  "primary":["abdominals"],"secondary":[],"equipment":["bodyweight"],"steps":["Hold."],"pictures":[]}]}})");
        server->responses[path("/catalog")] = withPlank;
        QByteArray program = programJson();
        program.replace(R"("exerciseId":1,)", R"("exerciseId":6,)");
        program.replace(R"("repsMin":8,"repsMax":12,"targetWeight":135,"targetUnit":"lb","targetSeconds":null)",
                        R"("repsMin":null,"repsMax":null,"targetWeight":null,"targetUnit":null,"targetSeconds":30)");
        startInTheEditor(program);
        QTRY_VERIFY(findVisible("itemSeconds"));
        QVERIFY(!findVisible("itemRampMode-same") && !findVisible("itemRampMode-ramp"));
    }

    void aReversedRangeIsCaughtBeforeSending()
    {
        startInTheEditor();
        replaceText("itemRepsMin", "15");
        QTRY_VERIFY(findVisible("itemError"));
        QCOMPARE(find("itemError")->property("text").toString(),
                 QStringLiteral("The top of the range is 1 to 100, and not below the bottom"));
        QVERIFY(requestsTo("PUT", "/routine-items/500").isEmpty());
        QCOMPARE(find("itemRepsMin")->property("text").toString(), QStringLiteral("15"));
    }

    void anOfflineSaveKeepsWhatWasTyped()
    {
        startInTheEditor();
        api->setBases(QString(), QStringLiteral("http://127.0.0.1:1/api/pride"));
        api->setPingDelays(60000, 60000);
        replaceText("itemSets", "4");
        QTRY_VERIFY_WITH_TIMEOUT(findVisible("itemError"), 10000);
        QCOMPARE(find("itemError")->property("text").toString(),
                 QStringLiteral("Can't reach Pride right now. Nothing was lost; try again."));
        QCOMPARE(find("itemSets")->property("text").toString(), QStringLiteral("4"));
    }

    void thePickerFollowsTheProfilesEquipmentAndAdds()
    {
        startInTheEditor();
        server->methodResponses["POST " + path("/routine-items")] = programJson();
        // The panel is open beside the routine from the start; no button opens it, and Mine is the default.
        QTRY_VERIFY(findVisible("exercisePicker"));
        QVERIFY(find("pickerMine")->property("chosen").toBool());
        // The profile has barbell and bodyweight: Barbell Curl fits; Kettlebell Halo and Pullups (a pull-up bar) don't.
        QTRY_COMPARE(countVisible("pickerRow"), 1);
        click(find("pickerEverything"));
        QTRY_COMPARE(countVisible("pickerRow"), 3);
        // The tiles are replaced as the list grows; the click waits for the new ones to be laid out.
        settle();
        QTRY_VERIFY(findVisible("pickerRow") && findVisible("pickerRow")->height() > 0);
        click(findVisible("pickerRow"));
        QTRY_COMPARE(lastBodyTo("POST", "/routine-items"), QJsonObject({{"routineId", 50}, {"exerciseId", 1}}));
        // The panel stays open for the next one.
        QVERIFY(findVisible("exercisePicker"));
    }

    void aDoubleClickOnATileAddsOnce()
    {
        startInTheEditor();
        server->methodResponses["POST " + path("/routine-items")] = programJson();
        QTRY_COMPARE(countVisible("pickerRow"), 1);
        settle();
        QQuickItem *tile = findVisible("pickerRow");
        QVERIFY(tile && tile->height() > 0);
        const QPoint centre = tile->mapToScene(QPointF(tile->width() / 2, tile->height() / 2)).toPoint();
        QTest::mouseClick(window(), Qt::LeftButton, Qt::NoModifier, centre);
        QTest::mouseClick(window(), Qt::LeftButton, Qt::NoModifier, centre);
        QTRY_COMPARE(requestsTo("POST", "/routine-items").size(), 1);
        QTest::qWait(300);
        QCOMPARE(requestsTo("POST", "/routine-items").size(), 1);
    }

    void aRemovedExerciseIsStillNamedInTheEditor()
    {
        QByteArray answer = programJson();
        answer.replace(R"("id":500,"exerciseId":1)", R"("id":500,"exerciseId":9)");
        startInTheEditor(answer);
        QCOMPARE(find("itemName")->property("text").toString(), QStringLiteral("Old Row"));
        QVERIFY(findVisible("itemGone"));
    }

    void removingAndReorderingItems()
    {
        QByteArray two = programJson();
        two.replace(R"("restSeconds":90,"note":null}]})",
                    R"("restSeconds":90,"note":null},{"id":501,"exerciseId":7,"sets":3,"repsMin":5,"repsMax":8,"targetWeight":null,"targetUnit":null,"targetSeconds":null,"targetDistance":null,"distanceUnit":null,"restSeconds":null,"note":null}]})");
        server->responses[path("/programs")] = twoPrograms();
        server->responses[path("/programs/5")] = two;
        start();
        QTRY_VERIFY(findVisible("todayPage"));
        programs->open(5);
        QTRY_COMPARE(programs->currentId(), 5);
        programs->openRoutine(50);
        nav->navigateTo("routine-page");
        QTRY_COMPARE(countVisible("itemRow"), 2);
        server->methodResponses["POST " + path("/routine-items/reorder")] = two;
        click(find("itemName"));
        QTest::keyClick(window(), Qt::Key_Down, Qt::AltModifier);
        QTRY_COMPARE(lastBodyTo("POST", "/routine-items/reorder"),
                     QJsonObject({{"routineId", 50}, {"order", QJsonArray{501, 500}}}));
        server->methodResponses["DELETE " + path("/routine-items/500")] = programJson();
        click(find("itemDelete"));
        QTRY_COMPARE(requestsTo("DELETE", "/routine-items/500").size(), 1);
    }

    void renamingTheRoutine()
    {
        startInTheEditor();
        server->methodResponses["PUT " + path("/routines/50")] = programJson();
        replaceText("routineNameField", "Upper A");
        QTRY_COMPARE(lastBodyTo("PUT", "/routines/50"), QJsonObject({{"title", "Upper A"}}));
    }

    // The program with routine 50's one item replaced by `item` (an item's JSON).
    static QByteArray programWithItem(const QByteArray &item)
    {
        QByteArray answer = programJson();
        const QByteArray tail = R"("note":null})";
        const int start = answer.indexOf(R"({"id":500)");
        const int end = answer.indexOf(tail, start) + tail.size();
        answer.replace(start, end - start, item);
        return answer;
    }

    // Pullups (7) as a distance item holding 5 in `unit` and `seconds` (JSON text) for its time.
    static QByteArray distanceItem(const QByteArray &seconds, const QByteArray &unit)
    {
        return "{\"id\":500,\"exerciseId\":7,\"sets\":1,\"repsMin\":null,\"repsMax\":null,\"targetWeight\":null,"
               "\"targetUnit\":null,\"targetSeconds\":" + seconds + ",\"targetDistance\":5,\"distanceUnit\":\"" + unit
               + "\",\"restSeconds\":null,\"note\":null}";
    }

    // Kettlebell Halo (5) becomes a timed exercise and Pullups (7) a distance one, which the fixture has none of.
    void makeTimedAndDistanceExercises()
    {
        QByteArray changed = catalogJson();
        const QByteArray halo = R"("measure":"weight_reps","region":"upper","removed":false,
  "primary":["shoulders"])";
        const QByteArray pullups = R"("measure":"reps","region":"upper","removed":false,
  "primary":["lats"])";
        QVERIFY(changed.contains(halo) && changed.contains(pullups));
        changed.replace(halo, QByteArray(halo).replace("weight_reps", "time"));
        changed.replace(pullups, QByteArray(pullups).replace("\"reps\"", "\"distance_time\""));
        server->responses[path("/catalog")] = changed;
    }

    void aTimeRowSavesItsSeconds()
    {
        makeTimedAndDistanceExercises();
        startInTheEditor(programWithItem(R"({"id":500,"exerciseId":5,"sets":3,"repsMin":null,"repsMax":null,"targetWeight":null,"targetUnit":null,"targetSeconds":30,"targetDistance":null,"distanceUnit":null,"restSeconds":null,"note":null})"));
        QCOMPARE(find("itemSeconds")->property("text").toString(), QStringLiteral("0:30"));
        QVERIFY(!findVisible("itemWeight"));
        server->methodResponses["PUT " + path("/routine-items/500")] = programJson();
        replaceText("itemSeconds", "1:30");
        QTRY_COMPARE(requestsTo("PUT", "/routine-items/500").size(), 1);
        const QJsonObject sent = lastBodyTo("PUT", "/routine-items/500");
        QCOMPARE(sent.value("targetSeconds").toInt(), 90);
        QCOMPARE(sent.value("sets").toInt(), 3);
        QVERIFY(sent.value("repsMin").isNull() && sent.value("targetWeight").isNull());
    }

    void aDistanceRowSavesDistanceUnitAndSeconds()
    {
        makeTimedAndDistanceExercises();
        const QByteArray item = R"({"id":500,"exerciseId":7,"sets":1,"repsMin":null,"repsMax":null,"targetWeight":null,"targetUnit":null,"targetSeconds":null,"targetDistance":null,"distanceUnit":null,"restSeconds":null,"note":null})";
        startInTheEditor(programWithItem(item));
        QVERIFY(findVisible("itemDistance") && findVisible("itemDistanceSeconds"));
        QVERIFY(!findVisible("itemSeconds") && !findVisible("itemWeight"));
        // Each answer is the program as the server would now hold it, so the rebuilt row is still a distance row.
        server->methodResponses["PUT " + path("/routine-items/500")] = programWithItem(distanceItem("null", "mi"));
        replaceText("itemDistance", "5");
        QTRY_COMPARE(requestsTo("PUT", "/routine-items/500").size(), 1);
        // The profile counts in pounds, so the distance starts in miles.
        QJsonObject sent = lastBodyTo("PUT", "/routine-items/500");
        QCOMPARE(sent.value("targetDistance").toDouble(), 5.0);
        QCOMPARE(sent.value("distanceUnit").toString(), QStringLiteral("mi"));
        QVERIFY(sent.value("targetSeconds").isNull());
        server->methodResponses["PUT " + path("/routine-items/500")] = programWithItem(distanceItem("1500", "mi"));
        settle();
        replaceText("itemDistanceSeconds", "25:00");
        QTRY_COMPARE(requestsTo("PUT", "/routine-items/500").size(), 2);
        sent = lastBodyTo("PUT", "/routine-items/500");
        QCOMPARE(sent.value("targetSeconds").toInt(), 1500);
        QCOMPARE(sent.value("targetDistance").toDouble(), 5.0);
        server->methodResponses["PUT " + path("/routine-items/500")] = programWithItem(distanceItem("1500", "km"));
        settle();
        click(find("itemDistanceUnit-km"));
        QTRY_COMPARE(requestsTo("PUT", "/routine-items/500").size(), 3);
        QCOMPARE(lastBodyTo("PUT", "/routine-items/500").value("distanceUnit").toString(), QStringLiteral("km"));
    }

    void choosingTheWeightUnitSendsIt()
    {
        startInTheEditor();
        server->methodResponses["PUT " + path("/routine-items/500")] = programJson();
        QCOMPARE(find("itemUnit")->property("text").toString(), QStringLiteral("lb"));
        click(find("itemUnit"));
        QTRY_COMPARE(requestsTo("PUT", "/routine-items/500").size(), 1);
        const QJsonObject sent = lastBodyTo("PUT", "/routine-items/500");
        QCOMPARE(sent.value("targetUnit").toString(), QStringLiteral("kg"));
        QCOMPARE(sent.value("targetWeight").toDouble(), 135.0);
    }

    void withNoRoutineOpenTheEditorSaysSoAndGoesBack()
    {
        server->responses[path("/programs")] = twoPrograms();
        start();
        QTRY_VERIFY(findVisible("todayPage"));
        nav->navigateTo("routine-page");
        QTRY_VERIFY(findVisible("routineMissing"));
        QVERIFY(!findVisible("exercisePicker"));
        click(find("routineMissingBack"));
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("programs-page"));
    }

    void anExerciseTheCatalogDoesNotKnowShowsOnlyItsNameAndRemove()
    {
        startInTheEditor(programWithItem(R"({"id":500,"exerciseId":99,"sets":3,"repsMin":8,"repsMax":12,"targetWeight":null,"targetUnit":null,"targetSeconds":null,"targetDistance":null,"distanceUnit":null,"restSeconds":null,"note":null})"));
        QCOMPARE(find("itemName")->property("text").toString(), QStringLiteral("An exercise this device doesn't know"));
        QVERIFY(findVisible("itemGone"));
        QVERIFY(findVisible("itemDelete"));
        QVERIFY(!findVisible("itemSets") && !findVisible("itemNote"));
    }

    void anItemGoneElsewhereLandsOnProgramsWithTheNotice()
    {
        startInTheEditor();
        server->methodStatuses["PUT " + path("/routine-items/500")] = 404;
        server->methodResponses["PUT " + path("/routine-items/500")] = R"({"status":"error","message":"not found"})";
        server->statuses[path("/programs/5")] = 404;      // the whole program is gone, which the re-fetch confirms
        replaceText("itemSets", "4");
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("programs-page"));
        QTRY_VERIFY(findVisible("programsNotice"));
        QCOMPARE(find("programsNotice")->property("text").toString(),
                 QStringLiteral("That was changed or removed on another device, so it's been closed here."));
    }

    void anItemGoneAloneLeavesTheProgramOpenAndSaysWhy()
    {
        startInTheEditor();
        server->methodStatuses["PUT " + path("/routine-items/500")] = 404;
        server->methodResponses["PUT " + path("/routine-items/500")] = R"({"status":"error","message":"not found"})";
        const int opens = requestsTo("GET", "/programs/5").size();
        replaceText("itemSets", "4");
        QTRY_VERIFY(requestsTo("GET", "/programs/5").size() > opens);
        QTRY_VERIFY(findVisible("itemError"));
        QCOMPARE(nav->currentPage(), QStringLiteral("routine-page"));
        QCOMPARE(programs->currentId(), 5);
    }

    void todayNamesAnExerciseItDoesNotKnow()
    {
        server->responses[path("/today")] = todayJson(R"([{"id":511,"exerciseId":99,"sets":3,"repsMin":8,"repsMax":12,
 "targetWeight":null,"targetUnit":null,"targetSeconds":null,"targetDistance":null,"distanceUnit":null,"restSeconds":null,"note":null}])");
        startOnToday();
        QTRY_COMPARE(countVisible("todayItem"), 1);
        QCOMPARE(find("todayItemName")->property("text").toString(), QStringLiteral("An exercise this device doesn't know"));
        QVERIFY(findVisible("todayItemGone"));
    }

    // ---- Own exercises and Add to a routine ----

    // Built from plain strings: moc stumbles on a raw string that opens a brace it does not close.
    static QByteArray sandbag(int id = 900, const char *name = "Sandbag Carry")
    {
        const QByteArray fields = R"("key":"own-0123456789abcdef","source":"own","licence":null,"category":null,)"
                                  R"("level":null,"measure":"distance_time","region":"upper","removed":false,)"
                                  R"("primary":["forearms"],"secondary":[],"equipment":["other"],"steps":["Walk."],"pictures":[])";
        return "{\"id\":" + QByteArray::number(id) + ",\"name\":\"" + name + "\"," + fields + "}";
    }

    void addingAnOwnExerciseOpensIt()
    {
        server->methodResponses["POST " + path("/exercises")] = "{\"status\":\"ok\",\"data\":" + sandbag() + "}";
        startSignedIn();
        click(find("addOwnExercise"));
        QTRY_VERIFY(findVisible("ownForm"));
        click(find("ownName"));
        type("Sandbag Carry");
        click(find("ownMeasure-distance_time"));
        click(find("ownPrimary-forearms"));
        click(find("ownEquipment-other"));
        click(find("ownSave"));
        QTRY_COMPARE(requestsTo("POST", "/exercises").size(), 1);
        const QJsonObject sent = lastBodyTo("POST", "/exercises");
        QCOMPARE(sent.value("name").toString(), QStringLiteral("Sandbag Carry"));
        QCOMPARE(sent.value("primary").toArray(), QJsonArray({"forearms"}));
        QTRY_VERIFY(findVisible("exercisePage"));
        QCOMPARE(find("exerciseName")->property("text").toString(), QStringLiteral("Sandbag Carry"));
    }

    void ownExerciseFormKeepsItsFieldsWhenRefused()
    {
        server->methodStatuses["POST " + path("/exercises")] = 503;
        server->methodResponses["POST " + path("/exercises")] = R"({"status":"error","message":"down"})";
        startSignedIn();
        click(find("addOwnExercise"));
        QTRY_VERIFY(findVisible("ownForm"));
        click(find("ownSave"));                       // nothing filled in: caught before sending
        QTRY_VERIFY(findVisible("ownError"));
        QCOMPARE(find("ownError")->property("text").toString(), QStringLiteral("A name is 1 to 120 characters"));
        QVERIFY(requestsTo("POST", "/exercises").isEmpty());
        click(find("ownName"));
        type("Sandbag Carry");
        click(find("ownMeasure-distance_time"));
        click(find("ownPrimary-forearms"));
        click(find("ownEquipment-other"));
        click(find("ownSave"));
        QTRY_COMPARE(find("ownError")->property("text").toString(), QStringLiteral("Pride couldn't do that just now. Try again."));
        QVERIFY(findVisible("ownForm"));
        QCOMPARE(find("ownName")->property("text").toString(), QStringLiteral("Sandbag Carry"));
    }

    void mineNarrowsToOwnExercises()
    {
        server->responses[path("/exercises")] = "{\"status\":\"ok\",\"data\":[" + sandbag() + "]}";
        startSignedIn();
        QTRY_VERIFY(findVisible("chip-mine-mine"));
        QTRY_COMPARE(countVisible("exerciseTile"), 4);
        click(find("chip-mine-mine"));
        QTRY_COMPARE(countVisible("exerciseTile"), 1);
    }

    void editingAndDeletingAnOwnExercise()
    {
        server->responses[path("/exercises")] = "{\"status\":\"ok\",\"data\":[" + sandbag() + "]}";
        server->methodResponses["PUT " + path("/exercises/900")] = "{\"status\":\"ok\",\"data\":" + sandbag(900, "Sandbag Walk") + "}";
        server->methodResponses["DELETE " + path("/exercises/900")] = R"({"status":"ok","data":{"routinesTouched":1,"hidden":false}})";
        startSignedIn();
        QTRY_COMPARE(catalog->own().size(), 1);
        catalog->open(900);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("editOwn"));
        QVERIFY(find("exerciseCredit")->property("text").toString().contains(QStringLiteral("your own")));
        click(find("editOwn"));
        QTRY_VERIFY(findVisible("ownForm"));
        QCOMPARE(find("ownName")->property("text").toString(), QStringLiteral("Sandbag Carry"));
        click(find("ownName"));
        QTest::keyClick(window(), Qt::Key_A, Qt::ControlModifier);
        type("Sandbag Walk");
        click(find("ownSave"));
        QTRY_COMPARE(lastBodyTo("PUT", "/exercises/900").value("name").toString(), QStringLiteral("Sandbag Walk"));
        QTRY_VERIFY(!findVisible("ownForm"));
        QVERIFY(!findVisible("deleteOwn"));            // Delete is quiet: it waits in the ⋯ menu
        click(find("exerciseMore"));
        QTRY_VERIFY(moreItem("exerciseMore", "deleteOwn"));
        pick(moreItem("exerciseMore", "deleteOwn"));
        QTRY_VERIFY(findVisible("confirmYes"));
        click(find("confirmYes"));
        QTRY_COMPARE(requestsTo("DELETE", "/exercises/900").size(), 1);
        QTRY_VERIFY(findVisible("catalogPage"));
    }

    void addingToARoutineFromTheExercisePage()
    {
        server->responses[path("/programs")] = twoPrograms();
        server->responses[path("/programs/5")] = programJson();
        server->methodResponses["POST " + path("/routine-items")] = programJson();
        startSignedIn();
        catalog->open(7);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("addToRoutine"));
        click(find("addToRoutine"));
        QTRY_VERIFY(findVisible("addToRoutinePopup"));
        QTRY_COMPARE(countVisible("addProgramRow"), 2);
        click(find("addProgramRow"));                  // the active one is listed first
        QTRY_COMPARE(countVisible("addRoutineRow"), 2);
        click(find("addRoutineRow"));
        QTRY_COMPARE(lastBodyTo("POST", "/routine-items"), QJsonObject({{"routineId", 50}, {"exerciseId", 7}}));
        QTRY_VERIFY(findVisible("addToRoutineDone"));
    }

    void aRefusedDeleteSaysWhyAndKeepsTheExercise()
    {
        server->responses[path("/exercises")] = "{\"status\":\"ok\",\"data\":[" + sandbag() + "]}";
        server->methodStatuses["DELETE " + path("/exercises/900")] = 503;
        server->methodResponses["DELETE " + path("/exercises/900")] = R"({"status":"error","message":"down"})";
        startSignedIn();
        QTRY_COMPARE(catalog->own().size(), 1);
        catalog->open(900);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("exerciseMore"));
        click(find("exerciseMore"));
        QTRY_VERIFY(moreItem("exerciseMore", "deleteOwn"));
        pick(moreItem("exerciseMore", "deleteOwn"));
        QTRY_VERIFY(findVisible("confirmYes"));
        click(find("confirmYes"));
        QTRY_VERIFY(findVisible("exerciseError"));
        QCOMPARE(find("exerciseError")->property("text").toString(), QStringLiteral("Pride couldn't do that just now. Try again."));
        QVERIFY(findVisible("exercisePage"));
        QCOMPARE(catalog->own().size(), 1);
    }

    void aRefusedAddToARoutineSaysWhy()
    {
        server->responses[path("/programs")] = twoPrograms();
        server->responses[path("/programs/5")] = programJson();
        server->methodStatuses["POST " + path("/routine-items")] = 503;
        server->methodResponses["POST " + path("/routine-items")] = R"({"status":"error","message":"down"})";
        startSignedIn();
        catalog->open(7);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("addToRoutine"));
        click(find("addToRoutine"));
        QTRY_COMPARE(countVisible("addProgramRow"), 2);
        click(find("addProgramRow"));
        QTRY_COMPARE(countVisible("addRoutineRow"), 2);
        click(find("addRoutineRow"));
        QTRY_VERIFY(findVisible("addToRoutineError"));
        QCOMPARE(find("addToRoutineError")->property("text").toString(), QStringLiteral("Pride couldn't do that just now. Try again."));
        QVERIFY(!findVisible("addToRoutineDone"));
    }

    void withNoProgramsAddToARoutinePointsToPrograms()
    {
        server->responses[path("/programs")] = R"({"status":"ok","data":[]})";
        startSignedIn();
        catalog->open(7);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("addToRoutine"));
        click(find("addToRoutine"));
        QTRY_VERIFY(findVisible("addToRoutineNoPrograms"));
        QVERIFY(findVisible("addToRoutineOpenPrograms"));
        QVERIFY(!findVisible("addToRoutineListError"));
    }

    void aProgramListThatCannotLoadIsNotAnEmptyOne()
    {
        server->statuses[path("/programs")] = 503;
        server->responses[path("/programs")] = R"({"status":"error","message":"down"})";
        startSignedIn();
        catalog->open(7);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("addToRoutine"));
        click(find("addToRoutine"));
        QTRY_VERIFY(findVisible("addToRoutineListError"));
        QCOMPARE(find("addToRoutineListError")->property("text").toString(), QStringLiteral("Pride couldn't do that just now. Try again."));
        QVERIFY(!findVisible("addToRoutineNoPrograms"));
    }

    void aProgramThatCannotBeOpenedReturnsToTheList()
    {
        server->responses[path("/programs")] = twoPrograms();
        server->statuses[path("/programs/5")] = 503;
        server->responses[path("/programs/5")] = R"({"status":"error","message":"down"})";
        startSignedIn();
        catalog->open(7);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("addToRoutine"));
        click(find("addToRoutine"));
        QTRY_COMPARE(countVisible("addProgramRow"), 2);
        click(find("addProgramRow"));
        QTRY_VERIFY(findVisible("addToRoutineError"));
        QTRY_COMPARE(countVisible("addProgramRow"), 2);
        QCOMPARE(countVisible("addRoutineRow"), 0);
    }

    void aRemovedExerciseCannotBeAddedToARoutine()
    {
        startSignedIn();
        catalog->open(9);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("exerciseGone"));
        QVERIFY(!findVisible("addToRoutine"));
    }

    // ---- The final review's fixes ----

    // The server goes out of reach after the page is up.
    void goOffline()
    {
        api->setBases(QString(), QStringLiteral("http://127.0.0.1:1/api/pride"));
        api->setPingDelays(60000, 60000);
    }

    void anOfflineProgramRenameKeepsTheTypedTitle()
    {
        startOnPrograms();
        goOffline();
        replaceText("programTitleField", "Summer");
        QTRY_VERIFY_WITH_TIMEOUT(findVisible("programsError"), 10000);
        QCOMPARE(find("programsError")->property("text").toString(),
                 QStringLiteral("Can't reach Pride right now. Nothing was lost; try again."));
        QCOMPARE(find("programTitleField")->property("text").toString(), QStringLiteral("Summer"));
    }

    void anOfflineRoutineRenameKeepsTheTypedTitle()
    {
        startInTheEditor();
        goOffline();
        replaceText("routineNameField", "Upper A");
        QTRY_VERIFY_WITH_TIMEOUT(findVisible("routineError"), 10000);
        QCOMPARE(find("routineError")->property("text").toString(),
                 QStringLiteral("Can't reach Pride right now. Nothing was lost; try again."));
        QCOMPARE(find("routineNameField")->property("text").toString(), QStringLiteral("Upper A"));
    }

    void aTypedIncrementSurvivesAnotherFieldsSave()
    {
        startSignedIn();
        nav->navigateTo("settings-page");
        QTRY_VERIFY(findVisible("upperIncrementField"));
        replaceText("upperIncrementField", "0.3");            // refused before sending, and left as typed
        QTRY_VERIFY(findVisible("settingsError"));
        server->methodResponses["PUT " + path("/profile")] = profileJson("done");
        click(find("units-kg"));
        QTRY_COMPARE(requestsTo("PUT", "/profile").size(), 1);
        QTRY_COMPARE(find("upperIncrementField")->property("text").toString(), QStringLiteral("0.3"));
        QCOMPARE(find("lowerIncrementField")->property("text").toString(), QStringLiteral("10"));
        // A saved increment lets go again: the field follows the profile once the server has the value.
        QByteArray answer = profileJson("done");
        answer.replace("5.0", "7.5");
        server->methodResponses["PUT " + path("/profile")] = answer;
        replaceText("upperIncrementField", "7.5");
        QTRY_COMPARE(requestsTo("PUT", "/profile").size(), 2);
        QTRY_COMPARE(find("upperIncrementField")->property("text").toString(), QStringLiteral("7.5"));
    }

    void aProgramListThatCouldNotBeFetchedIsNotNoProgramsYet()
    {
        server->statuses[path("/programs")] = 503;
        server->responses[path("/programs")] = R"({"status":"error","message":"down"})";
        start();
        QTRY_VERIFY(findVisible("todayPage"));
        nav->navigateTo("programs-page");
        QTRY_VERIFY(findVisible("programsListError"));
        QCOMPARE(find("programsListError")->property("text").toString(), QStringLiteral("Pride couldn't do that just now. Try again."));
        QVERIFY(!findVisible("programsEmpty"));
        server->statuses[path("/programs")] = 200;
        server->responses[path("/programs")] = twoPrograms();
        server->responses[path("/programs/5")] = programJson();
        click(find("programsListRetry"));
        QTRY_COMPARE(countVisible("programRow"), 2);
        QVERIFY(!findVisible("programsListError"));
    }

    void todayThatCouldNotBeFetchedOffersTryAgain()
    {
        server->statuses[path("/today")] = 503;
        server->responses[path("/today")] = R"({"status":"error","message":"down"})";
        startOnToday();
        QTRY_VERIFY(findVisible("todayUnavailable"));
        const int asked = requestsTo("/today").size();
        server->statuses[path("/today")] = 200;
        server->responses[path("/today")] = todayJson(curlItem());
        click(find("todayRetry"));
        QTRY_VERIFY(findVisible("nextUpCard"));
        QCOMPARE(requestsTo("/today").size(), asked + 1);
    }

    void aVisitToTodayAfterAFailedFirstFetchAsksAgain()
    {
        server->statuses[path("/today")] = 503;
        server->responses[path("/today")] = R"({"status":"error","message":"down"})";
        startOnToday();
        QTRY_VERIFY(findVisible("todayUnavailable"));
        QTRY_VERIFY(!programs->todayError().isEmpty());
        nav->navigateTo("catalog-page");
        QTRY_VERIFY(findVisible("catalogPage"));
        server->statuses[path("/today")] = 200;
        server->responses[path("/today")] = todayJson(curlItem());
        const int before = requestsTo("/today").size();
        nav->navigateTo("today-page");
        QTRY_VERIFY(findVisible("nextUpCard"));
        QVERIFY(requestsTo("/today").size() > before);
    }

    void deletingAnOwnExerciseARoutineUsesReloadsTheOpenProgram()
    {
        server->responses[path("/exercises")] = "{\"status\":\"ok\",\"data\":[" + sandbag() + "]}";
        server->responses[path("/programs")] = twoPrograms();
        server->responses[path("/programs/5")] = programJson();
        server->methodResponses["DELETE " + path("/exercises/900")] = R"({"status":"ok","data":{"routinesTouched":1,"hidden":false}})";
        startSignedIn();
        QTRY_COMPARE(catalog->own().size(), 1);
        programs->open(5);
        QTRY_COMPARE(programs->currentId(), 5);
        catalog->open(900);
        nav->navigateTo("exercise-page");
        QTRY_VERIFY(findVisible("exerciseMore"));
        click(find("exerciseMore"));
        QTRY_VERIFY(moreItem("exerciseMore", "deleteOwn"));
        pick(moreItem("exerciseMore", "deleteOwn"));
        QTRY_VERIFY(findVisible("confirmYes"));
        const int before = requestsTo("GET", "/programs/5").size();
        click(find("confirmYes"));
        QTRY_COMPARE(requestsTo("DELETE", "/exercises/900").size(), 1);
        QTRY_VERIFY(requestsTo("GET", "/programs/5").size() > before);
    }

    void thePickerOffersEverythingOnlyWhileItIsOff()
    {
        startInTheEditor();
        QTRY_VERIFY(findVisible("exercisePicker"));
        click(find("pickerField"));
        type("zzz");
        QTRY_VERIFY(findVisible("pickerNothing"));
        QVERIFY(find("pickerNothing")->property("text").toString().contains(QStringLiteral("Show everything?")));
        click(find("pickerEverything"));
        QTRY_COMPARE(find("pickerNothing")->property("text").toString(), QStringLiteral("No exercise by that name"));
    }

    void theEditorHasTheRoutineLeftAndTheAddPanelRight()
    {
        startInTheEditor();
        settle();
        QQuickItem *column = findVisible("routineColumn");
        QQuickItem *panel = findVisible("exercisePicker");
        QVERIFY(column && panel);
        // At 1600 wide the size step is 1.0: the panel is 400 and a card's picture 168 × 112 (3:2).
        QCOMPARE(panel->width(), qreal(400));
        QVERIFY(sceneRect(panel).left() >= sceneRect(column).right());
        QQuickItem *picture = find("itemPicture");
        QVERIFY(picture);
        QCOMPARE(picture->width(), qreal(168));
        QCOMPARE(picture->height(), qreal(112));
        QCOMPARE(find("routineSummary")->property("text").toString(), QStringLiteral("1 exercise · 3 sets"));
        QCOMPARE(find("routineBack")->property("text").toString(), QStringLiteral("‹ Upper/Lower"));
        QCOMPARE(find("routineNameField")->property("font").value<QFont>().pixelSize(),
                 preferences->property("sTitle").toInt());
        QCOMPARE(find("pickerTitle")->property("text").toString(), QStringLiteral("Add exercises"));
        // The routine already holds Barbell Curl, so its tile says so with a check.
        QTRY_VERIFY(pickerTile("Barbell Curl"));
        QCOMPARE(findIn(pickerTile("Barbell Curl"), "pickerTileLine")->property("text").toString(),
                 QStringLiteral("In this routine"));
        QVERIFY(findIn(pickerTile("Barbell Curl"), "pickerTileMark")->property("added").toBool());
        // The pencil puts the name into editing.
        click(find("routineRename"));
        QTRY_VERIFY(find("routineNameField")->hasActiveFocus());
        // On a 27" window the size step makes both bigger.
        window()->resize(2560, 1440);
        QTRY_COMPARE(panel->width(), qreal(598));                  // 460 × 1.3
        QTRY_COMPARE(find("itemPicture")->width(), qreal(218));    // 168 × 1.3, rounded
        QCOMPARE(find("itemPicture")->height(), qreal(145));       // 218 × 2/3, rounded
    }

    void theNarrowestWindowStillLeavesTheRoutineColumnRoom()
    {
        startInTheEditor();
        window()->resize(1100, 700);
        settle();
        QQuickItem *column = findVisible("routineColumn");
        QQuickItem *panel = findVisible("exercisePicker");
        QVERIFY(column && panel);
        QTRY_COMPARE(panel->width(), qreal(400));
        QVERIFY2(column->width() >= 480, qPrintable(QString::number(column->width())));
        QVERIFY(sceneRect(panel).left() >= sceneRect(column).right());
        QVERIFY(sceneRect(panel).right() <= window()->width());
        // Nothing scrolls sideways, and every field sits inside its card.
        QQuickItem *list = find("routineList");
        QVERIFY(list);
        QVERIFY(list->property("contentWidth").toReal() <= list->width());
        QQuickItem *row = find("itemRow");
        QVERIFY(sceneRect(row).right() <= sceneRect(column).right() + 0.5);
        for (const char *name : {"itemSets", "itemRepsMin", "itemRepsMax", "itemWeight", "itemUnit", "itemRest"}) {
            QQuickItem *field = find(name);
            QVERIFY2(field, name);
            QVERIFY2(sceneRect(row).contains(sceneRect(field)), name);
        }
    }

    void aLongNameWrapsToTwoLinesInsideItsCardAndItsTile()
    {
        const QString longName = QStringLiteral("Barbell Bench Press - Medium Grip With A Long Pause At The Chest");
        QByteArray changed = catalogJson();
        QVERIFY(changed.contains("\"name\":\"Barbell Curl\""));
        changed.replace("\"name\":\"Barbell Curl\"", "\"name\":\"" + longName.toUtf8() + "\"");
        server->responses[path("/catalog")] = changed;
        startInTheEditor();
        window()->resize(1100, 700);
        settle();
        QQuickItem *name = find("itemName");
        QQuickItem *row = find("itemRow");
        QVERIFY(name && row);
        QTRY_VERIFY(name->property("lineCount").toInt() <= 2);
        QVERIFY(name->property("truncated").toBool());
        QVERIFY(sceneRect(row).contains(sceneRect(name)));
        QVERIFY(sceneRect(name).right() <= sceneRect(find("itemDelete")).left());
        QTRY_VERIFY(pickerTile(longName));
        QQuickItem *tile = pickerTile(longName);
        QQuickItem *tileName = findIn(tile, "pickerTileName");
        QVERIFY(tileName);
        QVERIFY(tileName->property("lineCount").toInt() <= 2);
        QVERIFY(sceneRect(tile).contains(sceneRect(tileName)));
    }

    void anExerciseWithNoPicturesFillsItsSlotWithThePlaceholder()
    {
        startInTheEditor(programWithItem(R"({"id":500,"exerciseId":5,"sets":3,"repsMin":8,"repsMax":12,"targetWeight":null,"targetUnit":null,"targetSeconds":null,"targetDistance":null,"distanceUnit":null,"restSeconds":null,"note":null})"));
        QQuickItem *picture = find("itemPicture");
        QVERIFY(picture);
        QCOMPARE(picture->width(), qreal(168));
        QCOMPARE(picture->height(), qreal(112));
        QVERIFY(findIn(picture, "picturePlaceholder", true));
        click(find("pickerEverything"));
        QTRY_VERIFY(pickerTile("Kettlebell Halo"));
        QQuickItem *tile = pickerTile("Kettlebell Halo");
        QQuickItem *frame = findIn(tile, "pickerPicture");
        QVERIFY(frame);
        QVERIFY(frame->width() >= tile->width() - 2);
        QCOMPARE(frame->height(), qreal(qRound(frame->width() * 2 / 3)));
        QVERIFY(findIn(frame, "picturePlaceholder", true));
    }

    void clickingATileAddsItToTheEndAndShowsIt()
    {
        startInTheEditor(programWithItems(7), 7);
        server->methodResponses["POST " + path("/routine-items")] = programWithItems(8, 7);
        click(find("pickerEverything"));
        QTRY_VERIFY(pickerTile("Pullups"));
        QVERIFY(!findIn(pickerTile("Pullups"), "pickerTileMark")->property("added").toBool());
        settle();
        click(pickerTile("Pullups"));
        QTRY_COMPARE(lastBodyTo("POST", "/routine-items"), QJsonObject({{"routineId", 50}, {"exerciseId", 7}}));
        QTRY_COMPARE(countVisible("itemRow"), 8);
        // The tile now says the exercise is in the routine.
        QTRY_VERIFY(findIn(pickerTile("Pullups"), "pickerTileMark")->property("added").toBool());
        QCOMPARE(findIn(pickerTile("Pullups"), "pickerTileLine")->property("text").toString(),
                 QStringLiteral("In this routine"));
        // The list scrolled so the new card, the last one, is in view.
        QQuickItem *list = find("routineList");
        QVERIFY(list);
        QTRY_VERIFY(list->property("contentY").toReal() > 0);
        const QRectF view(list->mapToScene(QPointF(0, 0)), list->size());
        QTRY_VERIFY(lastItemRow() && view.contains(sceneRect(lastItemRow()).center()));
    }

    void aMuscleChipNarrowsThePanel()
    {
        startInTheEditor();
        click(find("pickerEverything"));
        QTRY_COMPARE(countVisible("pickerRow"), 3);
        click(find("pickerMuscle-biceps"));
        QTRY_COMPARE(countVisible("pickerRow"), 1);
        QVERIFY(pickerTile("Barbell Curl"));
        click(find("pickerMuscle-biceps"));
        QTRY_COMPARE(countVisible("pickerRow"), 3);
        click(find("pickerMine"));
        QTRY_COMPARE(countVisible("pickerRow"), 1);
    }

    void aNoteStartsAsALinkAndIsSentWithTheRow()
    {
        startInTheEditor();
        server->methodResponses["PUT " + path("/routine-items/500")] = programJson();
        QVERIFY(findVisible("itemAddNote"));
        QVERIFY(!findVisible("itemNote"));
        click(find("itemAddNote"));
        QTRY_VERIFY(findVisible("itemNote"));
        type("Slow down");
        QTest::keyClick(window(), Qt::Key_Return);
        QTRY_COMPARE(requestsTo("PUT", "/routine-items/500").size(), 1);
        const QJsonObject sent = lastBodyTo("PUT", "/routine-items/500");
        QCOMPARE(sent.value("note").toString(), QStringLiteral("Slow down"));
        QCOMPARE(sent.value("sets").toInt(), 3);
        QCOMPARE(sent.value("targetWeight").toDouble(), 135.0);
    }

    void deletingTheRoutineIsInItsMoreMenuAndAsksFirst()
    {
        startInTheEditor();
        server->methodResponses["DELETE " + path("/routines/50")] = programJson();
        click(find("routineMore"));
        QTRY_VERIFY(moreItem("routineMore", "routineDelete"));
        pick(moreItem("routineMore", "routineDelete"));
        QTRY_VERIFY(findVisible("confirmDialog"));
        click(find("confirmNo"));
        QTRY_VERIFY(!findVisible("confirmDialog"));
        QVERIFY(requestsTo("DELETE", "/routines/50").isEmpty());
        QCOMPARE(nav->currentPage(), QStringLiteral("routine-page"));
        click(find("routineMore"));
        QTRY_VERIFY(moreItem("routineMore", "routineDelete"));
        pick(moreItem("routineMore", "routineDelete"));
        QTRY_VERIFY(findVisible("confirmYes"));
        click(find("confirmYes"));
        QTRY_COMPARE(requestsTo("DELETE", "/routines/50").size(), 1);
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("programs-page"));
    }

    void skipWaitsForAListThatCouldNotLoadAndMakesNoSpareProgram()
    {
        server->statuses[path("/programs")] = 503;
        server->responses[path("/programs")] = R"({"status":"error","message":"down"})";
        startInTheIntro();
        QTRY_VERIFY(programs->listError().length() > 0);
        // Back is on the left and Skip on the right of the row.
        QVERIFY(find("introSkip")->x() > find("introBack")->x());
        click(find("introSkip"));
        QTRY_VERIFY(findVisible("introError"));
        QCOMPARE(find("introError")->property("text").toString(), QStringLiteral("Pride couldn't do that just now. Try again."));
        QVERIFY(requestsTo("POST", "/programs").isEmpty());
        QCOMPARE(nav->currentPage(), QStringLiteral("intro-page"));
        // Once the list answers, empty, the empty program is made.
        server->statuses[path("/programs")] = 200;
        server->responses[path("/programs")] = R"({"status":"ok","data":[]})";
        server->methodResponses["POST " + path("/programs")] = programJson();
        click(find("introSkip"));
        QTRY_COMPARE(lastBodyTo("POST", "/programs"), QJsonObject({{"title", "My program"}}));
        QTRY_COMPARE(nav->currentPage(), QStringLiteral("programs-page"));
    }

    void theOwnExerciseFormKeepsSaveAndCancelOutsideItsScrollingForm()
    {
        startSignedIn();
        click(find("addOwnExercise"));
        QTRY_VERIFY(findVisible("ownForm"));
        settle();
        for (const char *name : {"ownSave", "ownCancel"}) {
            QQuickItem *button = find(name);
            QVERIFY(button);
            for (QQuickItem *up = button->parentItem(); up; up = up->parentItem())
                QVERIFY2(up->objectName() != QLatin1String("ownForm"), name);
            QVERIFY(button->mapToScene(QPointF(0, button->height())).y() <= window()->height());
        }
    }

    // Makes a QML object from source with the app's own engine, so it has Preferences and the Pride module.
    QObject *make(const QByteArray &source)
    {
        QQmlComponent component(engine.get());
        component.setData("import QtQuick\nimport Pride\n" + source, QUrl());
        QObject *object = component.create();
        if (!object)
            qWarning() << component.errors();
        return object;
    }

    void theSharedPiecesWork()
    {
        startSignedIn();
        std::unique_ptr<QObject> more(make(R"(MoreMenu { items: [{name: "deleteIt", text: "Delete", danger: true}] })"));
        QVERIFY(more);
        QSignalSpy picked(more.get(), SIGNAL(picked(QString)));
        QMetaObject::invokeMethod(more.get(), "open");
        QCOMPARE(more->property("tip").toString(), QStringLiteral("More"));
        // The Menu's delegates are not QObject children of anything findChild reaches, so ask the Menu itself.
        QObject *menu = more->property("popupMenu").value<QObject *>();
        QVERIFY(menu);
        QObject *item = nullptr;
        for (int i = 0; i < menu->property("count").toInt() && !item; ++i) {
            QQuickItem *candidate = nullptr;
            QMetaObject::invokeMethod(menu, "itemAt", Q_RETURN_ARG(QQuickItem *, candidate), Q_ARG(int, i));
            if (candidate && candidate->objectName() == QLatin1String("deleteIt"))
                item = candidate;
        }
        QVERIFY(item);
        // Delete is quiet: even a danger item is drawn in the plain text colour (spec §2).
        QQuickItem *label = qobject_cast<QQuickItem *>(item)->property("contentItem").value<QQuickItem *>();
        QVERIFY(label);
        QCOMPARE(label->property("color").value<QColor>(), preferences->property("textPrimary").value<QColor>());
        QMetaObject::invokeMethod(item, "triggered");
        QCOMPARE(picked.count(), 1);
        QCOMPARE(picked.at(0).at(0).toString(), QStringLiteral("deleteIt"));

        std::unique_ptr<QObject> empty(make(R"(EmptyState { text: "Nothing yet."; actionText: "Log a workout" })"));
        QVERIFY(empty);
        QSignalSpy acted(empty.get(), SIGNAL(acted()));
        QObject *action = empty->findChild<QObject *>("emptyStateAction");
        QVERIFY(action && action->property("visible").toBool());
        QMetaObject::invokeMethod(action, "clicked");
        QCOMPARE(acted.count(), 1);

        std::unique_ptr<QObject> column(make(R"(PageColumn { width: 4000; height: 800 })"));
        QVERIFY(column);
        QCOMPARE(column->property("columnWidth").toReal(), qreal(1760));   // capped at sMaxContent
        column->setProperty("width", 1000);
        QCOMPARE(column->property("columnWidth").toReal(), qreal(1000 - 2 * 24 * 2));
    }
};

QTEST_MAIN(TestPages)
#include "tst_pages.moc"
