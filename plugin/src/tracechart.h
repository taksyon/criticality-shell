// plugin/src/tracechart.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "lazypainted.h"
#include "systemmonitor.h"

#include <QColor>
#include <QPointer>
#include <QStringList>
#include <QVariantList>

// The parameter display's recorder: the histories of a SystemMonitor by
// their keys, drawn from where they are kept, so no sample passes through
// QML. One picture for all of its traces, painted when a read comes in and
// it can be seen.
//
//   traces   the keys, `tones` their colours
//   limit    the ceiling; 0 finds a round one over what it shows, said in
//            `ceiling` in the `unit`
//   heat     a band a trace, from the first at the top, shaded by its value
//            (a pixel with several readings by the highest of them)
//   mark     where the pointer is, in px (-1 for nowhere): a line there,
//            and `marked` what each trace was then, in words, with `age`,
//            the seconds since
//
// Time goes by the clock, not by the sample: a tab read seldom while
// another was on show has its points further apart, and a stretch with
// nothing read is a gap.
class TraceChart : public LazyPaintedItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(SystemMonitor *monitor READ monitor WRITE setMonitor NOTIFY styleChanged)
    Q_PROPERTY(QStringList traces READ traces WRITE setTraces NOTIFY styleChanged)
    Q_PROPERTY(QVariantList tones READ tones WRITE setTones NOTIFY styleChanged)
    Q_PROPERTY(QString unit READ unit WRITE setUnit NOTIFY styleChanged)
    Q_PROPERTY(double limit READ limit WRITE setLimit NOTIFY styleChanged)
    Q_PROPERTY(bool heat READ heat WRITE setHeat NOTIFY styleChanged)
    Q_PROPERTY(double lineWidth READ lineWidth WRITE setLineWidth NOTIFY styleChanged)
    Q_PROPERTY(QColor gridColor READ gridColor WRITE setGridColor NOTIFY styleChanged)
    Q_PROPERTY(QColor backgroundColor READ backgroundColor WRITE setBackgroundColor NOTIFY styleChanged)
    Q_PROPERTY(QColor borderColor READ borderColor WRITE setBorderColor NOTIFY styleChanged)
    Q_PROPERTY(QColor markColor READ markColor WRITE setMarkColor NOTIFY styleChanged)
    Q_PROPERTY(double mark READ mark WRITE setMark NOTIFY markChanged)
    Q_PROPERTY(QStringList marked READ marked NOTIFY markChanged)
    Q_PROPERTY(double age READ age NOTIFY markChanged)
    Q_PROPERTY(QString ceiling READ ceiling NOTIFY ceilingChanged)
    // for the rig: how many times it was painted
    Q_PROPERTY(int paints READ paints NOTIFY ceilingChanged)

public:
    explicit TraceChart(QQuickItem *parent = nullptr);

    void paint(QPainter *painter) override;

    SystemMonitor *monitor() const { return m_monitor; }
    void setMonitor(SystemMonitor *monitor);
    QStringList traces() const { return m_traces; }
    void setTraces(const QStringList &v);
    QVariantList tones() const { return m_tones; }
    void setTones(const QVariantList &v);
    QString unit() const { return m_unit; }
    void setUnit(const QString &v);
    double limit() const { return m_limit; }
    void setLimit(double v);
    bool heat() const { return m_heat; }
    void setHeat(bool v);
    double lineWidth() const { return m_lineWidth; }
    void setLineWidth(double v);
    QColor gridColor() const { return m_grid; }
    void setGridColor(const QColor &v);
    QColor backgroundColor() const { return m_background; }
    void setBackgroundColor(const QColor &v);
    QColor borderColor() const { return m_border; }
    void setBorderColor(const QColor &v);
    QColor markColor() const { return m_markColor; }
    void setMarkColor(const QColor &v);
    double mark() const { return m_mark; }
    void setMark(double x);
    QStringList marked() const { return m_marked; }
    double age() const { return m_age; }
    QString ceiling() const { return m_ceiling; }
    int paints() const { return m_paints; }

Q_SIGNALS:
    void styleChanged();
    void markChanged();
    void ceilingChanged();

protected:
    void itemChange(ItemChange change, const ItemChangeData &value) override;

private:
    void look();
    void readMark();
    QColor tone(qsizetype i) const;

    QPointer<SystemMonitor> m_monitor;
    QStringList m_traces;
    QVariantList m_tones;
    QString m_unit;
    double m_limit = 0;
    bool m_heat = false;
    double m_lineWidth = 1.5;
    QColor m_grid, m_background, m_border, m_markColor;
    double m_mark = -1;
    QStringList m_marked;
    double m_age = 0;
    double m_scale = 1; // the ceiling drawn to
    QString m_ceiling;
    int m_paints = 0;
};
