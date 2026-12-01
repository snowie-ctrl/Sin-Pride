// Copied from Gluttony app/assets/Preferences.h at c1ed705; Pride's look ("Superbia") replaces Gula, goldColor is
// new, and units are gone (Pride keeps them on the server, in the profile).
#pragma once
#include <QColor>
#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QVariantMap>


// Every look and per-device choice, saved as an ini under %APPDATA%\Pride. Properties are found by reflection, so a
// new MEMBER is saved, clamped and resettable with no extra wiring.
class Preferences : public QObject
{
    Q_OBJECT

        // Type
    Q_PROPERTY(QString appFont            MEMBER appFont            NOTIFY appFontChanged)
    Q_PROPERTY(QString headingFont        MEMBER headingFont        NOTIFY headingFontChanged)
    Q_PROPERTY(int     fontSizeDisplay    MEMBER fontSizeDisplay    NOTIFY fontSizeDisplayChanged)
    Q_PROPERTY(int     fontSizeHeading    MEMBER fontSizeHeading    NOTIFY fontSizeHeadingChanged)
    Q_PROPERTY(int     fontSizeBody       MEMBER fontSizeBody       NOTIFY fontSizeBodyChanged)
    Q_PROPERTY(int     fontSizeLabel      MEMBER fontSizeLabel      NOTIFY fontSizeLabelChanged)
    Q_PROPERTY(int     fontSizeCaption    MEMBER fontSizeCaption    NOTIFY fontSizeCaptionChanged)
        // Shape and spacing
    Q_PROPERTY(int     cornerRadius       MEMBER cornerRadius       NOTIFY cornerRadiusChanged)
    Q_PROPERTY(int     controlRadius      MEMBER controlRadius      NOTIFY controlRadiusChanged)
    Q_PROPERTY(int     spacingSmall       MEMBER spacingSmall       NOTIFY spacingSmallChanged)
    Q_PROPERTY(int     spacingMedium      MEMBER spacingMedium      NOTIFY spacingMediumChanged)
    Q_PROPERTY(int     spacingLarge       MEMBER spacingLarge       NOTIFY spacingLargeChanged)
        // Colour
    Q_PROPERTY(QColor  backgroundPrimary   MEMBER backgroundPrimary   NOTIFY backgroundPrimaryChanged)
    Q_PROPERTY(QColor  backgroundSecondary MEMBER backgroundSecondary NOTIFY backgroundSecondaryChanged)
    Q_PROPERTY(QColor  backgroundTertiary  MEMBER backgroundTertiary  NOTIFY backgroundTertiaryChanged)
    Q_PROPERTY(QColor  surfaceArt          MEMBER surfaceArt          NOTIFY surfaceArtChanged)
    Q_PROPERTY(QColor  accentColor         MEMBER accentColor         NOTIFY accentColorChanged)
    Q_PROPERTY(QColor  accentDeep          MEMBER accentDeep          NOTIFY accentDeepChanged)
    Q_PROPERTY(QColor  accentSubtle        MEMBER accentSubtle        NOTIFY accentSubtleChanged)
    Q_PROPERTY(QColor  goldColor           MEMBER goldColor           NOTIFY goldColorChanged)
    Q_PROPERTY(QColor  borderColor         MEMBER borderColor         NOTIFY borderColorChanged)
    Q_PROPERTY(QColor  textPrimary         MEMBER textPrimary         NOTIFY textPrimaryChanged)
    Q_PROPERTY(QColor  textSecondary       MEMBER textSecondary       NOTIFY textSecondaryChanged)
    Q_PROPERTY(QColor  textMuted           MEMBER textMuted           NOTIFY textMutedChanged)
    Q_PROPERTY(QColor  dangerColor         MEMBER dangerColor         NOTIFY dangerColorChanged)
    Q_PROPERTY(QColor  successColor        MEMBER successColor        NOTIFY successColorChanged)
        // Browsing
    Q_PROPERTY(int     tileWidth           MEMBER tileWidth           NOTIFY tileWidthChanged)
    Q_PROPERTY(bool    filterPanelCollapsed MEMBER filterPanelCollapsed NOTIFY filterPanelCollapsedChanged)
        // Settings page
    Q_PROPERTY(QVariantMap defaults READ defaults CONSTANT)
    Q_PROPERTY(QString storagePath READ storagePath CONSTANT)

        // The size step (facelift spec §1): 1.0 below a 1900px window, 1.3 at or above. Read-only, so it is neither
        // saved nor reset; Main.qml tells it the window's width.
    Q_PROPERTY(double sizeScale READ sizeScale NOTIFY scaledChanged)
        // Scaled sizes the pages use: each is its base times sizeScale, rounded. They follow their base token too.
    Q_PROPERTY(int sTitle READ sTitle NOTIFY scaledChanged)
    Q_PROPERTY(int sHeading READ sHeading NOTIFY scaledChanged)
    Q_PROPERTY(int sBody READ sBody NOTIFY scaledChanged)
    Q_PROPERTY(int sLabel READ sLabel NOTIFY scaledChanged)
    Q_PROPERTY(int sCaption READ sCaption NOTIFY scaledChanged)
    Q_PROPERTY(int sEyebrow READ sEyebrow NOTIFY scaledChanged)
    Q_PROPERTY(int sTarget READ sTarget NOTIFY scaledChanged)
    Q_PROPERTY(int sName READ sName NOTIFY scaledChanged)
    Q_PROPERTY(int sCardTitle READ sCardTitle NOTIFY scaledChanged)
    Q_PROPERTY(int sGapS READ sGapS NOTIFY scaledChanged)
    Q_PROPERTY(int sGapM READ sGapM NOTIFY scaledChanged)
    Q_PROPERTY(int sGapL READ sGapL NOTIFY scaledChanged)
    Q_PROPERTY(int sRadius READ sRadius NOTIFY scaledChanged)
    Q_PROPERTY(int sControlRadius READ sControlRadius NOTIFY scaledChanged)
    Q_PROPERTY(int sControl READ sControl NOTIFY scaledChanged)
    Q_PROPERTY(int sTile READ sTile NOTIFY scaledChanged)
    Q_PROPERTY(int sRail READ sRail NOTIFY scaledChanged)
    Q_PROPERTY(int sMaxContent READ sMaxContent NOTIFY scaledChanged)

public:
    explicit Preferences(QObject *parent = nullptr);
    ~Preferences() override;

    static constexpr int WideWindow = 1900;
    static constexpr double WideScale = 1.3;

    double sizeScale() const { return m_sizeScale; }
    Q_INVOKABLE void setWindowWidth(int width);

    int sTitle() const { return scaled(fontSizeDisplay); }
    int sHeading() const { return scaled(fontSizeHeading); }
    int sBody() const { return scaled(fontSizeBody); }
    int sLabel() const { return scaled(fontSizeLabel); }
    int sCaption() const { return scaled(fontSizeCaption); }
    int sEyebrow() const { return scaled(11); }
    int sTarget() const { return scaled(20); }
    int sName() const { return scaled(16); }
    int sCardTitle() const { return scaled(22); }
    int sGapS() const { return scaled(spacingSmall); }
    int sGapM() const { return scaled(spacingMedium); }
    int sGapL() const { return scaled(spacingLarge); }
    int sRadius() const { return scaled(cornerRadius); }
    int sControlRadius() const { return scaled(controlRadius); }
    int sControl() const { return scaled(38); }
    int sTile() const { return scaled(tileWidth); }
    int sRail() const { return scaled(84); }
    int sMaxContent() const { return scaled(1760); }

    QVariantMap defaults() const { return m_defaults; }
    QString storagePath() const;
    Q_INVOKABLE QVariantMap limits(const QString &key) const;
    Q_INVOKABLE QStringList choices(const QString &key) const;
    Q_INVOKABLE void reset(const QString &key);
    Q_INVOKABLE void resetAll();
    // Settings › Colours: every colour token back to Superbia's, everything else as it is.
    Q_INVOKABLE void resetColours();

        // Type: Segoe UI for reading, the bundled heading face (spec §7) for headings and page titles.
    QString appFont =           QStringLiteral("Segoe UI");
    QString headingFont =       QStringLiteral("Cinzel");
    int     fontSizeDisplay =   44;   // a page's own title (facelift spec §2)
    int     fontSizeHeading =   18;   // section headings
    int     fontSizeBody =      14;   // body text, list rows, buttons
    int     fontSizeLabel =     13;   // tile titles, field labels, chips
    int     fontSizeCaption =   12;   // metadata, counts
        // Shape and spacing
    int     cornerRadius =      12;   // cards, tiles
    int     controlRadius =     8;    // buttons and fields; chips are fully round
    int     spacingSmall =      8;
    int     spacingMedium =     16;
    int     spacingLarge =      24;
        // Colour ("Superbia", spec §7): violet into royal purple, gold for crowns and suggestions, on a near-black
        // ink ground. Pictures always sit on surfaceArt.
    QColor  backgroundPrimary =   QColor(0x0e0b14); // ink: the page behind everything
    QColor  backgroundSecondary = QColor(0x1a1424); // surface: panels, the rail, cards and tiles
    QColor  backgroundTertiary =  QColor(0x251c33); // fields, hovered rows and tiles
    QColor  surfaceArt =          QColor(0x120e19); // under every picture
    QColor  accentColor =         QColor(0x8e5cf5); // royal: focus, selection; the gradient's end
    QColor  accentDeep =          QColor(0x6b3fd9); // violet: the gradient's start
    QColor  accentSubtle =        QColor(0x2b1f45); // a chosen chip, the active rail button
    QColor  goldColor =           QColor(0xe3b341); // crowns and suggestions only
    QColor  borderColor =         QColor(0x2f2542); // hairlines, field borders
    QColor  textPrimary =         QColor(0xede7f6);
    QColor  textSecondary =       QColor(0xc4b8da);
    QColor  textMuted =           QColor(0x8a7fa0); // placeholders, metadata, counts
    QColor  dangerColor =         QColor(0xe5484d); // errors; destructive buttons are outlined in it
    QColor  successColor =        QColor(0x4fbf8b);
        // Browsing
    int     tileWidth =         240;  // the Catalog's minimum tile width; tiles grow to fill the row
    bool    filterPanelCollapsed = false;

signals:
    void scaledChanged();
    void appFontChanged();
    void headingFontChanged();
    void fontSizeDisplayChanged();
    void fontSizeHeadingChanged();
    void fontSizeBodyChanged();
    void fontSizeLabelChanged();
    void fontSizeCaptionChanged();
    void cornerRadiusChanged();
    void controlRadiusChanged();
    void spacingSmallChanged();
    void spacingMediumChanged();
    void spacingLargeChanged();
    void backgroundPrimaryChanged();
    void backgroundSecondaryChanged();
    void backgroundTertiaryChanged();
    void surfaceArtChanged();
    void accentColorChanged();
    void accentDeepChanged();
    void accentSubtleChanged();
    void goldColorChanged();
    void borderColorChanged();
    void textPrimaryChanged();
    void textSecondaryChanged();
    void textMutedChanged();
    void dangerColorChanged();
    void successColorChanged();
    void tileWidthChanged();
    void filterPanelCollapsedChanged();

private slots:
    void scheduleSave();

private:
    int scaled(int base) const { return qRound(base * m_sizeScale); }
    double m_sizeScale = 1.0;
    void load();
    void save();
    QVariant clamped(const QString &key, const QVariant &value) const;

    QVariantMap m_defaults;
    QTimer m_saveTimer;
};
