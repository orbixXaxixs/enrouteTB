// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <QByteArray>
#include <QImage>
#include <QString>
#include <atomic>
#include <memory>

namespace Weather::Opera {
struct Decoded { QImage image; qint64 observed=0; QString error; };
Decoded decode(const QByteArray &bytes,qint64 expected,const std::shared_ptr<std::atomic_bool> &cancel,int resolution,bool dwd=false);
}
