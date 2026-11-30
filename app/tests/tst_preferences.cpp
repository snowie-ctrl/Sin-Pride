// Gluttony's app/tests/tst_preferences.cpp at c1ed705 is the model; Superbia's values, goldColor, and no units.
#include <QColor>
#include <QSettings>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "assets/Preferences.h"


class TestPreferences : public QObject
{
    Q_OBJECT

    QTemporaryDir dir;

    static QSettings file()
    {
        return QSettings(QSettings::IniFormat, QSettings::UserScope, QStringLiteral("Pride"), QStringLiteral("preferences"));
    }

private slots:
    void theSizeStepIsOneBelowNineteenHundredAndOnePointThreeFromIt()
    {
        Preferences p;
        QCOMPARE(p.sizeScale(), 1.0);
        p.setWindowWidth(1899);
        QCOMPARE(p.sizeScale(), 1.0);
        QSignalSpy changed(&p, &Preferences::scaledChanged);
        p.setWindowWidth(1900);
        QCOMPARE(p.sizeScale(), 1.3);
        QCOMPARE(changed.count(), 1);
        p.setWindowWidth(2560);
        QCOMPARE(changed.count(), 1);   // still wide: nothing to tell
        p.setWindowWidth(1280);
        QCOMPARE(p.sizeScale(), 1.0);
        QCOMPARE(changed.count(), 2);
    }

    void scaledTokensFollowTheStepAndTheirBase()
    {
        Preferences p;
        QCOMPARE(p.property("sTitle").toInt(), 44);
        QCOMPARE(p.property("sGapL").toInt(), 24);
        QCOMPARE(p.property("sRail").toInt(), 84);
        QCOMPARE(p.property("sMaxContent").toInt(), 1760);
        QCOMPARE(p.property("sTile").toInt(), 240);
        p.setWindowWidth(2560);
        QCOMPARE(p.property("sTitle").toInt(), 57);       // 44 * 1.3 = 57.2
        QCOMPARE(p.property("sGapL").toInt(), 31);        // 24 * 1.3 = 31.2
        QCOMPARE(p.property("sBody").toInt(), 18);        // 14 * 1.3 = 18.2
        QSignalSpy changed(&p, &Preferences::scaledChanged);
        p.setProperty("fontSizeBody", 16);
        QCOMPARE(changed.count(), 1);
        QCOMPARE(p.property("sBody").toInt(), 21);        // 16 * 1.3 = 20.8
    }

    void theSizeStepIsNeverSaved()
    {
        {
            Preferences p;
            p.setWindowWidth(2560);
            p.setProperty("tileWidth", 260);              // something is saved, so the file exists
        }
        QSettings settings = file();
        QVERIFY(!settings.contains("sizeScale"));
        QVERIFY(!settings.contains("sTitle"));
        Preferences again;
        QCOMPARE(again.sizeScale(), 1.0);
    }
    void initTestCase()
    {
        // Before any Preferences exists, so the owner's real ini is never read or written.
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, dir.path());
    }

    void init()
    {
        QSettings settings = file();
        settings.clear();
        settings.sync();
    }

    void theDefaultsAreSuperbia()
    {
        Preferences p;
        QCOMPARE(p.backgroundPrimary, QColor(0x0e0b14));
        QCOMPARE(p.backgroundSecondary, QColor(0x1a1424));
        QCOMPARE(p.accentColor, QColor(0x8e5cf5));
        QCOMPARE(p.accentDeep, QColor(0x6b3fd9));
        QCOMPARE(p.goldColor, QColor(0xe3b341));
        QCOMPARE(p.textPrimary, QColor(0xede7f6));
        QCOMPARE(p.appFont, QStringLiteral("Segoe UI"));
        QVERIFY(p.storagePath().contains(QStringLiteral("Pride")));
    }

    void onlyWhatDiffersIsSavedAndReadBack()
    {
        {
            Preferences p;
            p.setProperty("tileWidth", 260);
            p.setProperty("goldColor", QColor(0x112233));
        }
        QSettings settings = file();
        QCOMPARE(settings.value("tileWidth").toInt(), 260);
        QCOMPARE(settings.value("goldColor").toString(), QStringLiteral("#112233"));
        QVERIFY(!settings.contains("accentColor"));
        Preferences again;
        QCOMPARE(again.goldColor, QColor(0x112233));
        QCOMPARE(again.tileWidth, 260);
    }

    void aValueOutOfRangeIsClampedWhenRead()
    {
        {
            QSettings settings = file();
            settings.setValue("tileWidth", 9999);
            settings.setValue("cornerRadius", -4);
            settings.sync();
        }
        Preferences p;
        QCOMPARE(p.tileWidth, 320);
        QCOMPARE(p.cornerRadius, 0);
    }

    void aColourThatDoesNotReadKeepsTheDefault()
    {
        {
            QSettings settings = file();
            settings.setValue("accentColor", "not a colour");
            settings.sync();
        }
        Preferences p;
        QCOMPARE(p.accentColor, QColor(0x8e5cf5));
    }

    void resetColoursPutsEveryColourBackAndNothingElse()
    {
        Preferences p;
        p.setProperty("accentColor", QColor(0x00ff00));
        p.setProperty("goldColor", QColor(0x0000ff));
        p.setProperty("tileWidth", 260);
        p.resetColours();
        QCOMPARE(p.accentColor, QColor(0x8e5cf5));
        QCOMPARE(p.goldColor, QColor(0xe3b341));
        QCOMPARE(p.tileWidth, 260);
        p.reset("tileWidth");
        QCOMPARE(p.tileWidth, 240);
    }

    void thereAreNoUnitsHere()
    {
        Preferences p;
        // Pride keeps units on the server, in the profile (spec §3).
        QCOMPARE(p.metaObject()->indexOfProperty("units"), -1);
        QVERIFY(p.choices("units").isEmpty());
    }
};

QTEST_MAIN(TestPreferences)
#include "tst_preferences.moc"
