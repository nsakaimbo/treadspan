#pragma once

#include <stdint.h>

// One outstanding notification per subscriber. The EEPROM queue stays intact
// until the entire batch has been acknowledged, so a reconnect can replay it.
class SessionTransfer {
public:
    enum class Action { Idle, Send, Done, Disconnect };

    void subscribe(uint16_t handle) {
        connection = handle;
        index = 0;
        state = State::Ready;
    }

    void unsubscribe(uint16_t handle) {
        if (handle == connection) state = State::Offline;
    }

    void acknowledge(uint16_t handle) {
        if (handle != connection || state != State::Waiting) return;
        ++index;
        state = State::Ready;
    }

    Action next(uint32_t count, uint32_t now) {
        if (state == State::Offline) return Action::Idle;
        if (state == State::Waiting) {
            if (now - sentAt < 30000) return Action::Idle;
            // Retrying a packet on the same connection could misattribute a late ACK.
            state = State::Offline;
            return Action::Disconnect;
        }
        if (index < count) {
            state = State::Waiting;
            sentAt = now;
            return Action::Send;
        }
        if (state == State::Ready) {
            index = 0;
            state = State::Idle;
            return Action::Done;
        }
        return Action::Idle;
    }

    uint32_t sessionIndex() const { return index; }
    uint16_t handle() const { return connection; }

private:
    enum class State { Offline, Ready, Waiting, Idle };
    State state = State::Offline;
    uint16_t connection = 0;
    uint32_t index = 0;
    uint32_t sentAt = 0;
};
