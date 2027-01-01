import { useState } from 'react';
import { FAQ_ENTRIES } from './releaseData';

export function FaqChatSection() {
  const [openIdx, setOpenIdx] = useState<number | null>(0);

  return (
    <div className="rc-faq" role="list" aria-label="Frequently asked questions">
      {FAQ_ENTRIES.map((f, idx) => {
        const isOpen = openIdx === idx;
        return (
          <div key={f.q} className="rc-item" role="listitem">
            <button
              type="button"
              className={`rc-question ${isOpen ? 'is-open' : ''}`}
              aria-expanded={isOpen}
              onClick={() => setOpenIdx(isOpen ? null : idx)}
            >
              {f.q}
            </button>

            {isOpen && (
              <div className="rc-answer-row">
                <div className="rc-answer-bubble">{f.a}</div>
                <span className="rc-avatar" aria-hidden="true">
                  <img src={`${import.meta.env.BASE_URL}brand/symbol-dark.svg`} alt="" />
                </span>
              </div>
            )}
          </div>
        );
      })}
    </div>
  );
}
